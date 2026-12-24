#import "FaceAnalyzer.h"
#include <opencv2/core.hpp>
#include <opencv2/imgcodecs/ios.h>
#include <opencv2/imgproc.hpp>
#include <opencv2/objdetect/face.hpp>

@implementation FaceAnalyzer {
  cv::Ptr<cv::FaceDetectorYN> _detector;
  cv::Ptr<cv::FaceRecognizerSF> _recognizer;
}

- (NSArray<NSDictionary *> *)analyze:(UIImage *)image error:(NSError **)error {
  try {
    if (!_detector || !_recognizer) {
      NSString *detector = [NSBundle.mainBundle pathForResource:@"face_detection_yunet_2023mar"
        ofType:@"onnx" inDirectory:@"face_models"];
      NSString *recognizer = [NSBundle.mainBundle pathForResource:@"face_recognition_sface_2021dec"
        ofType:@"onnx" inDirectory:@"face_models"];
      if (!detector || !recognizer) throw std::runtime_error("Missing face models");
      _detector = cv::FaceDetectorYN::create(detector.fileSystemRepresentation, "", {320, 320}, 0.9f);
      _recognizer = cv::FaceRecognizerSF::create(recognizer.fileSystemRepresentation, "");
    }

    // Draw once to apply the EXIF orientation, including mirrored front camera images.
    CGFloat scale = MIN(1.0, 1280.0 / MAX(image.size.width, image.size.height));
    CGSize size = CGSizeMake(MAX(1, round(image.size.width * scale)), MAX(1, round(image.size.height * scale)));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    UIImage *upright = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
      [image drawInRect:CGRectMake(0, 0, size.width, size.height)];
    }];
    cv::Mat rgba, bgr, faces;
    UIImageToMat(upright, rgba, true);
    cv::cvtColor(rgba, bgr, cv::COLOR_RGBA2BGR);
    _detector->setInputSize(bgr.size());
    _detector->detect(bgr, faces);
    NSMutableArray *result = [NSMutableArray array];
    for (int i = 0; i < faces.rows; ++i) {
      const float *box = faces.ptr<float>(i);
      if (box[2] < 24 || box[3] < 24) continue;
      cv::Mat aligned, feature;
      _recognizer->alignCrop(bgr, faces.row(i), aligned);
      _recognizer->feature(aligned, feature);
      NSMutableArray *vector = [NSMutableArray arrayWithCapacity:feature.total()];
      for (size_t j = 0; j < feature.total(); ++j) [vector addObject:@(feature.ptr<float>()[j])];
      const int side = std::min({cvRound(std::max(box[2], box[3]) * 1.5), bgr.cols, bgr.rows});
      const int x = std::clamp(cvRound(box[0] + (box[2] - side) / 2), 0, bgr.cols - side);
      const int y = std::clamp(cvRound(box[1] + (box[3] - side) / 2), 0, bgr.rows - side);
      cv::Mat crop = rgba(cv::Rect(x, y, side, side)).clone();
      if (side > 256) cv::resize(crop, crop, {256, 256});
      NSData *jpeg = UIImageJPEGRepresentation(MatToUIImage(crop), 0.85);
      if (!jpeg) throw std::runtime_error("Face crop failed");
      [result addObject:@{@"score": @(box[14]), @"vector": vector,
                          @"crop": jpeg}];
    }
    return result;
  } catch (const std::exception &exception) {
    if (error) *error = [NSError errorWithDomain:@"NeuG.Face" code:1
      userInfo:@{NSLocalizedDescriptionKey: @(exception.what())}];
    return nil;
  } catch (...) {
    if (error) *error = [NSError errorWithDomain:@"NeuG.Face" code:2 userInfo:nil];
    return nil;
  }
}
@end
