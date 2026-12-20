# 1.0.0

The first stable release. Nothing changes since 0.15.0.

# 0.15.0

- **A release build for Android no longer crashes when it starts.** LiteRT 2 brings
  libraries of Google Play for downloading models, and with them WorkManager, which the
  code shrinker broke. They are left out now, which also makes the app smaller.
- The package can be published.

# 0.14.0

- No changes. The version follows the other packages.

# 0.13.0

- No changes. The version follows the other packages.

# 0.12.0

- No changes. The version follows the other packages.

# 0.11.0

- Swift Package Manager: LiteRT 2.4.1 for iOS and for macOS 12 or newer.
- CocoaPods keeps TensorFlowLiteC 2.17, the newest pod that Google publishes. There
  is none for macOS, where the app builds without object detection.
- The iOS simulator on an Intel Mac has no runtime with Swift Package Manager,
  because Google's framework has none.

# 0.10.0

- No changes. The version follows the other packages.

# 0.9.0

- No changes. The version follows the other packages.

# 0.8.0

- No changes. The version follows the other packages.

# 0.7.0

- LiteRT 2.4.2 on Android (was 1.4.2). The app packages `libLiteRt.so` instead
  of `libtensorflowlite_jni.so`, which adds 1.6 MB per ABI. Detections on the
  default XNNPACK path are the same, see `baselines/litert-2.md`.
- `ext.litertVersion` set by the app now changes the runtime that is packaged.
  Before, it changed only the headers the plugin compiled against.
- **Breaking:** minSdk 24 and Flutter 3.44 or newer.

# 0.6.0

- **Gained an iOS side**: a podspec carrying the `TensorFlowLiteC`
  dependency and a no-op registrar. Its presence in the app is also what
  `duet_media_ios.podspec` looks for at `pod install` time - iOS links
  the runtime statically, so the opt-in has to reach the compiler.
- Depending on this package is what puts `libtensorflowlite_jni.so` in
  an Android APK, links `TensorFlowLiteC` into an iOS binary, and makes
  `queryDeviceCapabilities().supportsObjectDetection` report `true`.

# 0.5.0

- Initial release. Adds the on-device detection runtime to an app that
  uses `duet_media`; without it, `duet_media` builds and runs without
  the ~4.3 MB TFLite runtime and object detection reports itself as
  unavailable.
