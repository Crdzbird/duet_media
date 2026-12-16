# duet_media

[![style: very good analysis][very_good_analysis_badge]][very_good_analysis_link]
[![License: MIT][license_badge]][license_link]

A Flutter camera plugin for Android, iOS and macOS.

- Preview, photos and video with sound, pause and resume, HEVC, timelapse and
  length limits.
- The front and back camera at the same time, as two files or one combined video.
- Motion, human presence and low-light analysis, and object detection with a
  TensorFlow Lite model. All of it runs in native code on the device.
- Detections can take a photo, start a recording or start streaming by
  themselves.
- JPEG frame streaming, torch, zoom, focus and exposure.
- Recovery when another app, the system or a cable takes the camera away.

## Platforms

| | Android 7+ (API 24) | iOS 15+ | macOS 10.15+ |
|---|---|---|---|
| One camera | Yes | Yes | Yes |
| Two cameras at once | Android 11+, some devices | iPhone XS/XR or newer | No |
| Object detection | With `duet_media_detection` | With `duet_media_detection` | With `duet_media_detection`, macOS 12+ |

Ask `queryDeviceCapabilities()` before you offer dual camera or object detection.
[Its macOS and iOS details](../duet_media_darwin/README.md) are in a table of
their own.

## Installation

```yaml
dependencies:
  duet_media: ^0.12.0
  duet_media_detection: ^0.12.0   # only for object detection
```

`duet_media_detection` adds the LiteRT runtime, about 6 MB per ABI on Android and
8 MB on iOS. Leave it out if you only need the camera. Motion, human and low-light
analysis work without it. [More about the runtime](doc/detection.md).

Android, in `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
```

iOS and macOS, in `Info.plist`. iOS closes an app that asks for the camera without
these:

```xml
<key>NSCameraUsageDescription</key>
<string>Shows the camera preview and records video.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Records sound with the video.</string>
```

A sandboxed macOS app also needs the camera and audio input entitlements. Swift
Package Manager and CocoaPods both work without further setup.

## Quick start

```dart
import 'package:duet_media/duet_media.dart';

final controller = DuetCameraController();
await controller.start();

// In build():
DuetCameraView(controller: controller);

// Later:
final photo = await controller.takePicture();
final video = await controller.media.recordFor(const Duration(seconds: 10));
await controller.media.saveToGallery(video.filePath);
```

`start(lens: DuetLensDirection.front)` opens the front camera and `startDual()` both.

Object detection, with a model file of yours:

```dart
await controller.media.startFrameAnalysis(
  DuetFrameAnalysisConfig.forProfile(
    DuetPowerProfile.balanced,
    modelPath: model,
  ),
);
controller.media.analysisStream.listen((result) {
  if (result.objectDetected) print(result.objectType.label);
});
```

Listen to the errors, also in a prototype. A lost camera, a missing permission and
an overheated phone are all reported there:

```dart
controller.media.errorStream.listen((e) => print('${e.code}: ${e.message}'));
```

## Guides

- [Cameras](doc/cameras.md): the controller, several cameras, dual mode, frame
  rate, controls, orientation, app lifecycle and recovery.
- [Recording and photos](doc/recording.md): files, background recording, gallery.
- [Detection](doc/detection.md): the runtime, models, actions, tracking, zones and
  incidents.
- [Heat and power](doc/power.md): which settings matter, with measurements.
- [Frame streaming](doc/streaming.md): JPEG frames and their size.

Complete apps in small steps: [selfie recorder](doc/cookbook/selfie_recorder.md),
[security camera](doc/cookbook/security_cam.md), [dual vlog](doc/cookbook/dual_vlog.md)
and [doorbell](doc/cookbook/detection_doorbell.md). The
[example](example) shows every option.

## Three imports

| Import | Contains |
|---|---|
| `package:duet_media/camera.dart` | Preview, photos, recording, controls |
| `package:duet_media/detection.dart` | Analysis, power profiles, tracking, zones, overlays |
| `package:duet_media/duet_media.dart` | Both |

The import only changes what your editor offers. What makes the app smaller is to
leave `duet_media_detection` out of the `pubspec.yaml`.

[license_badge]: https://img.shields.io/badge/license-MIT-blue.svg
[license_link]: https://opensource.org/licenses/MIT
[very_good_analysis_badge]: https://img.shields.io/badge/style-very_good_analysis-B22C89.svg
[very_good_analysis_link]: https://pub.dev/packages/very_good_analysis
