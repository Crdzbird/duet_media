# duet_media_detection

Adds object detection to [`duet_media`](https://pub.dev/packages/duet_media).

```bash
flutter pub add duet_media_detection
```

That is all. There is nothing to import or configure: the package brings the LiteRT
(TensorFlow Lite) runtime into the app, and `duet_media` finds it there.

```dart
final model = await detectionModelFromAsset('assets/model.tflite');

DuetCamera(analysis: DuetFrameAnalysisConfig(modelPath: model))
```

It adds about 6 MB on Android and 8 MB on iOS. The model is yours to choose, and
[the guide][guide] has one to start with. Leave this package out of an app that needs
only the camera: photos, video, motion and people work without it.

On macOS, it needs macOS 12 and Swift Package Manager.

[guide]: https://github.com/Crdzbird/duet_media/blob/main/duet_media/doc/detection.md
