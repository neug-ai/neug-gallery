#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
// Called on the serial photo worker. OpenCV's detectors reuse internal buffers.
@interface FaceAnalyzer : NSObject
- (nullable NSArray<NSDictionary *> *)analyze:(UIImage *)image error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
