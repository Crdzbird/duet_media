# Selfie recorder

The front camera over the whole screen, with a record button, a photo button and
a timer. The result goes to the gallery.

```dart
class SelfieRecorder extends StatelessWidget {
  const SelfieRecorder({super.key});

  Future<void> _stop(DuetCameraController controller) async {
    final video = await controller.stopRecordingAndAwaitFile();
    await controller.saveToGallery(video.filePath);
  }

  @override
  Widget build(BuildContext context) => DuetCamera(
    lens: DuetLensDirection.front,
    fit: DuetPreviewFit.cover,
    builder: (context, controller) {
      final isRecording = controller.value.isRecording;
      return Align(
        alignment: Alignment.bottomCenter,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: Icon(isRecording ? Icons.stop : Icons.videocam),
              onPressed: isRecording
                  ? () => _stop(controller)
                  : () => controller.startRecording(
                      codec: DuetVideoCodec.hevc,
                    ),
            ),
            IconButton(
              icon: const Icon(Icons.camera_alt),
              onPressed: () =>
                  controller.takePicture(flash: DuetFlashMode.auto),
            ),
          ],
        ),
      );
    },
  );
}
```

The preview of a front camera is mirrored, as people expect. HEVC makes files about
half as big as the default H.264.

On iOS, `saveToGallery` needs `NSPhotoLibraryAddUsageDescription` in `Info.plist`.

## Add to it

- **A time limit:** `startRecording(maxDuration: const Duration(seconds: 30))`. The
  button changes back by itself, because `controller.value` follows the camera. The
  file is then in `controller.value.lastVideo`.
- **A timer:** read `controller.recordingElapsed` once per second.
- **A steady picture:** give `DuetCamera` a
  `resolution: DuetResolutionConfig(stabilization: DuetStabilizationMode.cinematic)`.
- **A slow zoom:** `controller.setZoom(2, ramp: const Duration(milliseconds: 800))`.
- **A timelapse:** `startRecording(timelapseSpeed: 8)`. It has no sound.
