/// Adds the on-device detection runtime to an app using `duet_media`.
///
/// This library is intentionally empty. The package has no Dart API: its
/// entire job is to bring the TFLite runtime into the build, which
/// happens through its native dependencies. Add it to `pubspec.yaml` and
/// object detection works; leave it out and the app ships ~4.3 MB
/// smaller per ABI, with motion, human and low-light analysis still
/// fully functional.
///
/// ```yaml
/// dependencies:
///   duet_media: ^0.6.0
///   duet_media_detection: ^0.6.0   # remove to drop the runtime
/// ```
///
/// Detection APIs stay on `package:duet_media/detection.dart` either
/// way — check `queryDeviceCapabilities().supportsObjectDetection`
/// before offering a model-backed feature.
library;
