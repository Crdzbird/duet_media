<p align="center">
  <img src="doc/images/banner.webp" alt="duet_media: both cameras in one Flutter widget" width="100%">
</p>

[![pub package](https://img.shields.io/pub/v/duet_media.svg)](https://pub.dev/packages/duet_media)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://opensource.org/licenses/MIT)
[![style: very good analysis](https://img.shields.io/badge/style-very_good_analysis-B22C89.svg)](https://pub.dev/packages/very_good_analysis)

A camera for Flutter apps on Android, iOS and macOS. One widget asks for the
permission, opens the camera, shows it and closes it again. It can also run the
front and back camera together, and recognize objects without a server.

<p align="center">
  <img src="doc/images/camera.webp" alt="One camera, recording a video" width="30%">
  <img src="doc/images/dual.webp" alt="Both cameras, the front one in a corner" width="30%">
  <img src="doc/images/detection.webp" alt="Boxes around a cat and a table" width="30%">
</p>

## Start in two steps

**1. Add the package.**

```bash
flutter pub add duet_media
```

Android needs nothing else. For iOS and macOS, say in `Info.plist` why you need the
camera. The system closes an app that does not:

```xml
<key>NSCameraUsageDescription</key>
<string>Takes photos and videos.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Records sound with the video.</string>
```

**2. Show the camera.**

```dart
import 'package:duet_media/duet_media.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const MaterialApp(home: CameraPage()));

class CameraPage extends StatelessWidget {
  const CameraPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DuetCamera(
      builder: (context, controller) => SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: IconButton.filled(
            icon: const Icon(Icons.camera_alt),
            onPressed: controller.takePicture,
          ),
        ),
      ),
    ),
  );
}
```

That is a complete app. Pinch to zoom, tap to focus and long press to lock the
focus work already. When the user refuses the permission, the widget says so and
offers to try again. When the app is hidden, it releases the camera.

## What do you want to do?

`controller` is the one that `builder` gives you.

| To do this | Write this |
|---|---|
| Take a photo | `final path = await controller.takePicture();` |
| Start a video | `await controller.startRecording();` |
| Stop it and get the file | `final video = await controller.stopRecordingAndAwaitFile();` |
| Record ten seconds | `await controller.recordFor(const Duration(seconds: 10));` |
| Change to the other camera | `await controller.flipCamera();` |
| Save to the gallery | `await controller.saveToGallery(path);` |
| Zoom, or turn on the light | `controller.setZoom(2)`, `controller.setTorch(enabled: true)` |
| Open the front camera first | `DuetCamera(lens: DuetLensDirection.front)` |
| Fill the screen | `DuetCamera(fit: DuetPreviewFit.cover)` |
| Know what the camera does | `controller.value.isRecording`, `.zoom`, `.lastError` and more |

`builder` runs again whenever `controller.value` changes, so a button that reads
it is always right:

```dart
IconButton(
  icon: Icon(controller.value.isRecording ? Icons.stop : Icons.videocam),
  onPressed: controller.value.isRecording
      ? controller.stopRecording
      : controller.startRecording,
)
```

A photo or a video is in the cache folder of your app, which the system may empty.
Copy it, or save it to the gallery, to keep it. Saving to the gallery also needs `NSPhotoLibraryAddUsageDescription` on iOS, and the
permission `WRITE_EXTERNAL_STORAGE` on Android 9 and older, which your app has to ask
for.

## Both cameras at once

```dart
const DuetCamera(dual: true)
```

The back camera fills the widget, and the front camera is in the corner. A
recording gives you one file per camera, or
[one combined video](doc/recording.md) on Android. Not every phone can run two
cameras; one that cannot shows a single camera.

## Recognize objects

Add the runtime:

```bash
flutter pub add duet_media_detection
```

Save a TensorFlow Lite model as `assets/model.tflite` and list it under `assets:` in
your `pubspec.yaml`. [EfficientDet-Lite0][model] (4.4 MB) is a good first one. Then:

```dart
// once, for example in initState
final model = await detectionModelFromAsset('assets/model.tflite');

// in build
DuetCamera(
  analysis: DuetFrameAnalysisConfig(
    modelPath: model,
    allowedObjects: const {DuetDetectedObject.person, DuetDetectedObject.cat},
    actions: const DuetDetectionActions(takePhoto: true),
  ),
  onAnalysis: (result) {
    if (result.objectDetected) debugPrint(result.objectType.label);
  },
)
```

`onAnalysis` runs for every analyzed frame, also when nothing is in it. The widget
draws the boxes. With `actions`, the plugin takes the photo by itself,
or starts a recording, without waiting for Dart.

Only a model needs `duet_media_detection`, which adds about 6 MB on Android and
8 MB on iOS. Without it, `DuetFrameAnalysisConfig()` still finds motion, people
and bad light.

## Platforms

| | Android 7+ | iOS 15+ | macOS 10.15+ |
|---|---|---|---|
| Preview, photos, video | Yes | Yes | Yes |
| Motion, people and low light | Yes | Yes | Yes |
| Streaming frames as JPEG | Yes | Yes | Yes |
| Zoom, torch, focus, exposure | Yes | Yes | No |
| Both cameras at once | Android 11+, some phones | iPhone XS, XR or newer | No |
| Object detection | Yes | Yes | macOS 12+ |

A sandboxed macOS app also needs the camera and audio input entitlements. Swift
Package Manager and CocoaPods both work.

## Open the camera yourself

`DuetCamera` is made of parts that you can use on their own, for example to keep
the controller in a BLoC:

```dart
final controller = DuetCameraController();
await controller.start();          // or startDual()

Center(child: DuetCameraView(controller: controller))

await controller.dispose();
```

`DuetCameraLifecycle` releases the camera while the app is hidden, and
`DuetCameraRecovery` opens it again when another app took it.

## When something goes wrong

Every problem has a code and arrives in one place, and in `controller.value.lastError`:

```dart
controller.errorStream.listen((error) => print('${error.code}: ${error.message}'));
```

A call that fails also throws, for when you want to react right there:

```dart
import 'package:flutter/services.dart';

try {
  await controller.startRecording();
} on PlatformException catch (error) {
  showMessage(error.code);      // permission_denied without the microphone
}
```

| Code | What to do |
|---|---|
| `permission_denied` | The user said no. Ask them to allow it in the settings. |
| `camera_disconnected` | Another app took the camera. `DuetCamera` opens it again. |
| `model_load_failed` | Check the model path, and that `duet_media_detection` is in your `pubspec.yaml`. |

When the camera does not open at all, `DuetCamera` says so and offers to try again.

## Permissions

The plugin asks when something is missing: for the camera when it opens, and for the
microphone when you record. Android asks for both at once, so that there is only one
dialog. To explain the question first, ask it yourself with any permission package.

An app without sound, such as one that only takes photos, never asks for the
microphone:

```dart
const DuetCamera(audioEnabled: false)      // or controller.start(audioEnabled: false)
```

Its recordings are silent. The store still lists the microphone for your app, until you
remove it from `AndroidManifest.xml`. The first tag of that file needs
`xmlns:tools="http://schemas.android.com/tools"` for it:

```xml
<uses-permission android:name="android.permission.RECORD_AUDIO" tools:node="remove" />
```

With sound, a user who refuses the microphone still gets the camera.
`startRecording()` then fails with `permission_denied`, and
`startRecording(audioEnabled: false)` works.

## Guides

- [Cameras](doc/cameras.md): choosing a camera, dual mode, frame rate, controls.
- [Recording and photos](doc/recording.md): quality, HEVC, timelapse, recording
  in the background, timed photos.
- [Detection](doc/detection.md): models, actions, tracking objects, zones.
- [Streaming](doc/streaming.md): frames as JPEG, for a server or a second screen.
- [Heat and battery](doc/power.md): what costs power, with measurements.
- [Testing your app](doc/testing.md): a fake camera for tests without a device.
- [Coming from the camera package](doc/migrating.md): what replaces what.

Step by step: a [selfie recorder](doc/cookbook/selfie_recorder.md), a
[security camera](doc/cookbook/security_cam.md), a
[dual vlog](doc/cookbook/dual_vlog.md) and a
[doorbell](doc/cookbook/detection_doorbell.md). There are also
[three example apps](https://github.com/Crdzbird/duet_media/tree/main/examples).

## Status

The API is stable: only a major version breaks it, and the [changelog](CHANGELOG.md)
says how. `DuetRecordingEngine.mediaCodec` is still experimental.

On Android, the tests run on a Pixel 7 Pro and on emulators. On iOS they run in the
simulator, which has no camera, so a first look on your own iPhone is worth it. If
something is different there, please
[open an issue](https://github.com/Crdzbird/duet_media/issues).

MIT license. The cat in the pictures is Chelsea, by Stefan van der Walt (CC0).

[model]: https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/android/lite-model_efficientdet_lite0_detection_metadata_1.tflite
