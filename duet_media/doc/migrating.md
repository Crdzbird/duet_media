# Coming from the camera package

[Back to the README](../README.md)

The official [camera](https://pub.dev/packages/camera) package covers more platforms,
the web among them. Choose this one for both cameras at once, detection without a
server, or a camera screen that handles the permission, the app lifecycle and a lost
camera by itself.

## The short way

Most of a `camera` screen is work that `DuetCamera` does: `availableCameras`,
`initialize`, `didChangeAppLifecycleState`, `dispose` and the `AspectRatio`. Delete it,
and keep your buttons in the `builder`:

```dart
DuetCamera(
  builder: (context, controller) => IconButton(
    icon: const Icon(Icons.camera_alt),
    onPressed: () async => upload(await controller.takePicture()),
  ),
)
```

## Name by name

With a controller of your own:

| `camera` | `duet_media` |
|---|---|
| `CameraController(camera, preset)` | `DuetCameraController()` |
| `availableCameras()` | `controller.queryDeviceCapabilities()`, then `.cameras` |
| `initialize()` | `start()`, which takes the side, the size and the camera id |
| `CameraPreview(controller)` | `DuetCameraView(controller: controller)` |
| `takePicture()` gives an `XFile` | `takePicture()` gives the path |
| `startVideoRecording()` | `startRecording()` |
| `stopVideoRecording()` | `stopRecordingAndAwaitFile()`, then `.filePath` |
| `enableAudio: false` | `startRecording(audioEnabled: false)` |
| `setDescription(other)` | `flipCamera()`, or `switchCamera(id)` |
| `setZoomLevel(2)` | `setZoom(2)` |
| `setFlashMode(FlashMode.torch)` | `setTorch(enabled: true)` |
| `setFlashMode(FlashMode.auto)` | `takePicture(flash: DuetFlashMode.auto)` |
| `startImageStream` | `startStreaming()` and `streamFrameStream`, see below |
| `CameraException` | `PlatformException`, with a `code` |

## What is different

- **`initialize` exists, but it is not the one you know.** It opens a camera without
  the preview. `start()` does both.
- **`stopRecording()` gives no file.** It returns at once. Use
  `stopRecordingAndAwaitFile()`.
- **Streamed frames are JPEG**, with the rotation that shows them upright, and not raw
  YUV. See [streaming](streaming.md).
- **One camera session per app.** Two controllers do not share the camera: the newer
  one takes it.
- **Android asks for the microphone together with the camera.** The
  [README](../README.md#permissions) tells how an app without sound avoids that.
