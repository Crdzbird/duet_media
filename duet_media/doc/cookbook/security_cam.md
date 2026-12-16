# Cookbook: Security camera

An always-on watcher that records when a person enters a zone, survives
camera loss, and degrades gracefully on hot hardware.

## Detection with auto-record

```dart
await controller.initialize(mode: SingleCameraMode(cameraId: back.id));
await controller.startPreview();

await controller.startFrameAnalysis(DuetFrameAnalysisConfig(
  modelPath: modelPath, // see "Model asset setup" in the README
  detectionThreshold: 0.6,
  allowedObjects: {DuetDetectedObject.person},
  consecutiveHits: 3, // suppress single-frame misclassifications
  actions: const DuetDetectionActions(
    startRecording: true,
    // Sliding window: each new sighting extends the clip...
    recordingDuration: Duration(seconds: 15),
    // ...but never past this hard cap.
    maxRecordingDuration: Duration(minutes: 2),
  ),
  debounce: const Duration(seconds: 3),
  // Battery: keep the analysis worker at ~30% duty regardless of model
  // speed or thermals; skipFrames becomes the floor.
  analysisLoadTarget: 0.3,
));
```

Every finalized clip arrives as `VideoFileReady` (with a
`thumbnailPath` poster) on `controller.media.captureEventStream` -
detection-triggered recordings and manual ones alike.

## Only the driveway counts

Zones are pure Dart: combine the tracker with a polygon monitor. Draw the zone
as you see the preview, and tell the monitor how the preview turns the camera
image. Detection boxes arrive in sensor orientation, so without the rotation a
phone held upright would watch a strip at the side instead of the bottom:

```dart
final monitor = DuetZoneMonitor(
  rotationDegrees: back.sensorOrientation, // 90 on most phones, held upright
  zones: [
    DuetDetectionZone.rect(
      name: 'driveway',
      rect: const Rect.fromLTRB(0.1, 0.4, 0.9, 1.0), // normalized
    ),
  ],
);
final tracked = DuetDetectionTracker().bind(
  controller.media.analysisStream.forCamera(back.id),
);
monitor.bind(tracked).listen((frame) {
  for (final event in frame.events) {
    if (event is DuetZoneEntered) notify('Person in the driveway');
  }
});

// When the device can turn while it watches:
controller.media.deviceRotationStream.listen((degrees) {
  monitor.rotationDegrees = (back.sensorOrientation - degrees) % 360;
});
```

## Staying alive

```dart
// Camera unplugged / claimed / thermally killed -> documented recovery.
DuetCameraRecovery(
  controller: controller,
  onRecovered: () => controller.startFrameAnalysis(analysisConfig),
).start();

// Thermal degradation is automatic (analysis cadence, then stream fps,
// then recording); the rungs surface as CaptureInfo events:
controller.media.captureEventStream.listen((event) {
  if (event is CaptureInfo) log(event.message);
});
```

Low light? Every `DuetAnalysisResult` carries `isLowLight` and
`luminance` so you can warn that detection is unreliable in the dark.
