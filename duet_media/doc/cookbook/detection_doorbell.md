# Doorbell

Takes a photo of whoever is at the door and shows a live picture while they are
there. Nothing leaves the phone unless you send it. It needs `duet_media_detection`
and a model, see [Detection](../detection.md).

```dart
final model = await detectionModelFromAsset('assets/model.tflite');

DuetCamera(
  analysis: DuetFrameAnalysisConfig(
    modelPath: model,
    allowedObjects: const {DuetDetectedObject.person},
    consecutiveHits: 3,
    actions: const DuetDetectionActions(
      takePhoto: true,
      photoInterval: Duration(seconds: 30),
      startStreaming: true,
    ),
    stream: const DuetStreamConfig(
      fps: 5,
      maxWidth: 640,
      duration: Duration(seconds: 8),
    ),
  ),
  onReady: (controller) {
    controller.photoStream.listen((photo) => ring(photo.filePath));
    controller.streamFrameStream.listen((frame) => send(frame.jpegBytes));
  },
)
```

- There is at most one photo every 30 seconds.
- The frames are JPEG pictures, ready for `Image.memory` or a server. They stop eight
  seconds after the person has left.

## Add to it

**Something else for a dog.** An entry here replaces `actions` for that object:

```dart
perClassActions: const {
  DuetDetectedObject.dog: DuetDetectionActions(takePhoto: true),
},
```

**A better model, without a restart.** The old one keeps working until the new one
is loaded, and stays when the new one is broken:

```dart
await controller.setDetectionModel(betterModel);
```

**The night.** `result.isLowLight` is true when it is too dark for the model. Use
`result.motionDetected` then.
