# Security camera

Records when somebody enters the driveway, and keeps working when the camera is
taken away or the phone gets hot. It needs `duet_media_detection` and a model, see
[Detection](../detection.md).

## Record when a person is there

```dart
final model = await detectionModelFromAsset('assets/model.tflite');

DuetCamera(
  analysis: DuetFrameAnalysisConfig.forProfile(
    DuetPowerProfile.eco,
    modelPath: model,
    allowedObjects: const {DuetDetectedObject.person},
    consecutiveHits: 3,
    actions: const DuetDetectionActions(
      startRecording: true,
      recordingDuration: Duration(seconds: 15),
      maxRecordingDuration: Duration(minutes: 2),
    ),
  ),
  onReady: (controller) => controller.videoFileStream.listen(
    (video) => upload(video.filePath),
  ),
)
```

- A recording lasts 15 seconds, and longer while the person stays, up to two minutes.
- `consecutiveHits: 3` ignores an object that the model sees in one frame only.
- `eco` looks less often and only when something moves, which saves battery.

`onReady` is called once, so it is the place to listen. When another app takes the
camera, `DuetCamera` opens it again and goes on with the analysis.

## Watch only the driveway

A zone is a part of the picture as you see it, from 0 to 1 in each direction:

```dart
final camera = controller.value.activeCamera!;
final monitor = DuetZoneMonitor(
  rotationDegrees: camera.sensorOrientation,
  zones: [
    DuetDetectionZone.rect(
      name: 'driveway',
      rect: const Rect.fromLTRB(0.1, 0.4, 0.9, 1),
    ),
  ],
);

final tracked = DuetDetectionTracker().bind(controller.analysisStream);
monitor.bind(tracked).listen((frame) {
  for (final event in frame.events) {
    if (event is DuetZoneEntered) notify('Somebody is in the driveway');
  }
});
```

`rotationDegrees` is needed because the boxes refer to the sensor, which lies on its
side in most phones. If the screen can turn while the camera watches, set it again:

```dart
controller.addListener(() {
  final turned = controller.value.deviceRotationDegrees;
  monitor.rotationDegrees = (camera.sensorOrientation - turned) % 360;
});
```

## Good to know

- A hot phone analyzes less often before it stops recording. `controller.infoStream`
  says when.
- `result.isLowLight` is true when it is too dark for the model to be reliable.
