# Cookbook: Detection doorbell

Answer "who's at the door?" without streaming video to a server: detect
people on-device, snapshot them, and push JPEG frames to your UI only
while someone is actually there.

## Person-triggered snapshot + stream

```dart
await controller.startFrameAnalysis(DuetFrameAnalysisConfig(
  modelPath: modelPath,
  detectionThreshold: 0.6,
  allowedObjects: {DuetDetectedObject.person},
  consecutiveHits: 3, // 3 analyzed frames in a row before acting
  actions: const DuetDetectionActions(
    takePhoto: true,
    startStreaming: true,
    photoInterval: Duration(seconds: 30), // at most one snapshot per 30 s
  ),
  // JPEG frames flow only during (and shortly after) a sighting.
  stream: const DuetStreamConfig(
    fps: 5,
    maxWidth: 640,
    duration: Duration(seconds: 8),
  ),
  debounce: const Duration(seconds: 2),
));

controller.media.streamFrameStream.listen((frame) {
  // frame.jpegBytes is a ready-to-render JPEG — show it or forward it.
  updateDoorbellFeed(frame.jpegBytes);
});
```

Snapshots surface as `PhotoCaptured` events (and
`value.lastPhotoPath`); each extension of the stream window means the
person is still there.

## Different classes, different reactions

Per-class actions let one config treat visitors and, say, delivery dogs
differently:

```dart
perClassActions: {
  DuetDetectedObject.person:
      DuetDetectionActions(takePhoto: true, startStreaming: true),
  DuetDetectedObject.dog: DuetDetectionActions(takePhoto: true),
},
```

Categories without an entry fall back to `actions`; an all-false entry
silences its category entirely.

## Swapping models without downtime

Ship a small model and upgrade it in place — analysis, preview and the
stream keep running while the new model loads on the worker thread:

```dart
await controller.setDetectionModel(betterModelPath);
```

A failed load keeps the old model running and reports
`model_load_failed` — the doorbell never goes blind because an update
was corrupt.

## Night mode

`DuetAnalysisResult.isLowLight` (threshold configurable via
`lowLightThreshold`) tells you when detection is unreliable; a doorbell
might switch to plain motion alerts (`motionDetected`) after dark.
