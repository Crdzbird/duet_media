# Dual vlog

Film yourself and what you see at the same time.

```dart
DuetCamera(
  dual: true,
  builder: (context, controller) {
    final camera = controller.value;
    return Align(
      alignment: Alignment.bottomCenter,
      child: IconButton.filled(
        icon: Icon(camera.isRecording ? Icons.stop : Icons.videocam),
        onPressed: camera.isRecording
            ? () => save(controller)
            : controller.startRecording,
      ),
    );
  },
)
```

Each camera writes its own file, and both have the sound:

```dart
Future<void> save(DuetCameraController controller) async {
  final count = controller.value.isDualSession ? 2 : 1;
  final videos = await controller.stopRecordingAndAwaitFiles(count: count);
  for (final video in videos) {
    await controller.saveToGallery(video.filePath);
  }
}
```

A phone that cannot run two cameras shows one, so `count` depends on
`isDualSession`. To hide the feature on such a phone, ask
`(await controller.queryDeviceCapabilities()).supportsDualCamera`.

## One video instead of two

On Android, the plugin can put both pictures into one video while it records:

```dart
await controller.startRecording(
  composite: const DuetCompositeConfig(pipFraction: 0.35),
);
```

The back camera fills the video, and the front camera is in the corner
`pipPosition`. `frontIsMain: true` swaps them, and
`layout: DuetCompositeLayout.sideBySide` gives each camera one half. You get one
file. iOS answers with the error `unsupported`.

## Your own layout

Two `DuetCameraView`s show the two cameras anywhere you like:

```dart
final controller = DuetCameraController();
await controller.startDual();

Row(
  children: [
    Expanded(child: DuetCameraView(controller: controller)),
    Expanded(
      child: DuetCameraView(
        controller: controller,
        camera: DuetPreviewCamera.secondary,
      ),
    ),
  ],
)
```

`DuetCamera` uses 720p for each camera, because few phones can do more with two.
`startDual` takes the sizes as parameters.
