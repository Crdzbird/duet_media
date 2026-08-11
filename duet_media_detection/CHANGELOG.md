# 0.6.0 (unreleased)

- **Gained an iOS side**: a podspec carrying the `TensorFlowLiteC`
  dependency and a no-op registrar. Its presence in the app is also what
  `duet_media_ios.podspec` looks for at `pod install` time — iOS links
  the runtime statically, so the opt-in has to reach the compiler.
- Depending on this package is what puts `libtensorflowlite_jni.so` in
  an Android APK, links `TensorFlowLiteC` into an iOS binary, and makes
  `queryDeviceCapabilities().supportsObjectDetection` report `true`.

# 0.5.0

- Initial release. Adds the on-device detection runtime to an app that
  uses `duet_media`; without it, `duet_media` builds and runs without
  the ~4.3 MB TFLite runtime and object detection reports itself as
  unavailable.
