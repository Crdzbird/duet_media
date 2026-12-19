# Examples

## A complete camera app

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
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton.filled(
              icon: const Icon(Icons.camera_alt),
              onPressed: controller.takePicture,
            ),
            IconButton.filled(
              icon: Icon(
                controller.value.isRecording ? Icons.stop : Icons.videocam,
              ),
              onPressed: controller.value.isRecording
                  ? controller.stopRecording
                  : controller.startRecording,
            ),
            IconButton.filled(
              icon: const Icon(Icons.flip_camera_ios),
              onPressed: controller.flipCamera,
            ),
          ],
        ),
      ),
    ),
  );
}
```

## Both cameras

```dart
const DuetCamera(dual: true)
```

## Boxes around objects

Needs `duet_media_detection` in your `pubspec.yaml`, and a model in your assets.

```dart
final model = await detectionModelFromAsset('assets/model.tflite');

DuetCamera(analysis: DuetFrameAnalysisConfig(modelPath: model))
```

## Apps to run

- [camera_only](https://github.com/Crdzbird/duet_media/tree/main/examples/camera_only):
  photo, video, flip, both cameras and motion, in a few small files.
- [detection](https://github.com/Crdzbird/duet_media/tree/main/examples/detection):
  object detection with its settings and what it costs.
- [The full demo](https://github.com/Crdzbird/duet_media/tree/main/duet_media/example):
  every option of the plugin.
