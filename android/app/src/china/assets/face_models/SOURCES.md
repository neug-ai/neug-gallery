# Bundled face models

- `face_detection_yunet_2023mar.onnx`: [OpenCV Zoo YuNet](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet), SHA-256 `8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4`.
- `face_recognition_sface_2021dec.onnx`: [OpenCV Zoo SFace](https://github.com/opencv/opencv_zoo/tree/main/models/face_recognition_sface), SHA-256 `0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79`.

The Android `china` build and the iOS app bundle the same two models. Both run on the device. YuNet detects faces and uses the [MIT license](LICENSE-YuNet.txt). SFace extracts facial features and uses the [Apache License 2.0](LICENSE-SFace.txt).
