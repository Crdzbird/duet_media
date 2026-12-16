# Cookbook: Selfie recorder

A front-camera recorder with a mirrored preview, tap-to-focus,
long-press AE/AF lock, flash photos, and HEVC clips - driven entirely
by `DuetCameraController`, so the UI needs no state bookkeeping of its
own.

## Setup

```dart
final controller = DuetCameraController();

Future<void> setUp() async {
  final caps = await controller.media.queryDeviceCapabilities();
  final front = caps.cameras
      .firstWhere((c) => c.lensDirection == DuetLensDirection.front);
  await controller.initialize(
    mode: SingleCameraMode(cameraId: front.id),
    primaryResolution: const DuetResolutionConfig(
      preset: DuetResolutionPreset.fhd1080,
      stabilization: DuetStabilizationMode.cinematic, // iOS; ON on Android
    ),
  );
  await controller.startPreview();
}
```

## The whole UI off one listenable

```dart
ValueListenableBuilder<DuetCameraValue>(
  valueListenable: controller,
  builder: (context, value, _) {
    if (value.textureIds == null || !value.isPreviewing) {
      return const CircularProgressIndicator();
    }
    return Column(children: [
      Expanded(
        child: DuetCameraPreview(
          media: controller.media,
          textureIds: value.textureIds!,
          mirror: true, // selfie convention
          // Long-press locks AE/AF at the pressed point; the next tap
          // releases it.
          onLockChanged: (locked) => debugPrint('AE/AF lock: $locked'),
        ),
      ),
      Row(children: [
        IconButton(
          icon: Icon(value.isRecording ? Icons.stop : Icons.videocam),
          onPressed: value.isRecording
              ? controller.stopRecording
              : () => controller.startRecording(
                    codec: DuetVideoCodec.hevc, // half the file size
                  ),
        ),
        IconButton(
          icon: const Icon(Icons.camera_alt),
          onPressed: () =>
              controller.takePicture(flash: DuetFlashMode.auto),
        ),
      ]),
    ]);
  },
)
```

Recording state comes from the native session, so a `maxDuration`
auto-stop or a thermal shutdown flips the button with no extra code.
When the clip finalizes, `value.lastVideoPath` carries the file and the
`VideoFileReady` event on `controller.media.captureEventStream` carries
a ready-made poster frame (`thumbnailPath`) for your gallery tile.

## Polish

- **Exposure slider**: clamp to `value.activeCamera?.minExposureOffset`
  / `maxExposureOffset` and call `controller.setExposureOffset(ev)` on
  drag end.
- **Cinematic zoom moves**: `controller.setZoom(2.0, ramp:
  const Duration(milliseconds: 800))` glides instead of jumping.
- **Timelapse selfies**: `startRecording(timelapseSpeed: 8)` - video
  only, 8 minutes of getting ready becomes a 1-minute clip.
