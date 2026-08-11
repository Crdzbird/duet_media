# 0.6.0 (unreleased)

- No changes of its own; version tracks the federated set. Depending on
  this package is what puts `libtensorflowlite_jni.so` in an Android
  APK, and what makes
  `queryDeviceCapabilities().supportsObjectDetection` report `true`.

# 0.5.0

- Initial release. Adds the on-device detection runtime to an app that
  uses `duet_media`; without it, `duet_media` builds and runs without
  the ~4.3 MB TFLite runtime and object detection reports itself as
  unavailable.
