# Cookbook: Dual vlog

Film yourself and the scene at once: both cameras live on screen, and
one tap records either two synchronized files or a single composited
picture-in-picture clip.

## Dual session

```dart
final caps = await controller.media.queryDeviceCapabilities();
if (!caps.supportsDualCamera) {
  // Fall back to single mode; not all hardware runs two cameras at once.
  return;
}
final front = caps.cameras
    .firstWhere((c) => c.lensDirection == DuetLensDirection.front);
final back = caps.cameras
    .firstWhere((c) => c.lensDirection == DuetLensDirection.back);

await controller.initialize(
  mode: DualCameraMode(frontCameraId: front.id, backCameraId: back.id),
  // 720p per camera is the reliable dual-mode budget on most devices.
  primaryResolution:
      const DuetResolutionConfig(preset: DuetResolutionPreset.hd720),
  secondaryResolution:
      const DuetResolutionConfig(preset: DuetResolutionPreset.hd720),
);
await controller.startPreview();
```

## Two previews

```dart
Row(children: [
  Expanded(
    child: DuetCameraPreview(
      media: controller.media,
      textureIds: value.textureIds!,
      // primary = back camera
    ),
  ),
  Expanded(
    child: DuetCameraPreview(
      media: controller.media,
      textureIds: value.textureIds!,
      camera: DuetPreviewCamera.secondary,
      cameraId: front.id, // gestures reach the right lens
      mirror: true,
    ),
  ),
])
```

## Recording: two files or one

```dart
// Two synchronized files, one videoFileReady per camera; the
// microphone sound is in both (VideoFileReady.hasAudio says so).
await controller.startRecording();

// OR one composited picture-in-picture file (Android; with sound):
await controller.startRecording(
  composite: const DuetCompositeConfig(
    // defaults: back full-canvas, front inset bottom-right at 30%
    pipFraction: 0.35,
  ),
);
```

`DuetCompositeConfig(layout: DuetCompositeLayout.sideBySide)` splits
the canvas instead, one camera above the other in a tall video and next to
each other in a wide one; `frontIsMain: true` swaps which camera fills it.
One `videoFileReady` (with a poster `thumbnailPath`) arrives for the
single composited file.

Notes:

- `DuetCompositeConfig.pipPosition` is the corner that the viewer of the
  video sees, however the phone was held.
- Composite is Android-only until the iOS Metal compositor lands; iOS
  rejects it with `unsupported`, so gate the toggle on `Platform`.
- Detection works per-camera in dual mode too: pass
  `camera: DuetDetectionCamera.both` to `startFrameAnalysis` and each
  result carries its source `cameraId`.
