# Cameras

[Back to the README](../README.md)

- [The camera widget](#the-camera-widget)
- [Your own controller](#your-own-controller)
- [Which cameras there are](#which-cameras-there-are)
- [Both cameras](#both-cameras)
- [Frame rate and size](#frame-rate-and-size)
- [Zoom, light, focus and exposure](#zoom-light-focus-and-exposure)
- [When the camera is taken away](#when-the-camera-is-taken-away)
- [Showing the texture yourself](#showing-the-texture-yourself)

## The camera widget

`DuetCamera` does everything a camera screen has to do: it asks for the permission,
opens the camera, shows it, releases it while the app is hidden, opens it again when
it was taken away, and closes it.

| Parameter | What it does |
|---|---|
| `lens` | The side to open. The back by default |
| `dual` | Opens both sides, if the device can |
| `audioEnabled` | False for an app without sound, which never asks for the microphone |
| `resolution` | Size, frame rate and stabilization |
| `fit` | Shows the whole picture, or fills the space with it |
| `analysis`, `onAnalysis` | What to look for, and each result |
| `builder` | Your buttons, over the picture |
| `overlayBuilder` | Something else than boxes over the picture |
| `onReady` | Called once with the controller, to listen to its streams |
| `errorBuilder`, `placeholder` | What to show without a camera, and before it is open |

`lens`, `dual`, `audioEnabled` and `resolution` are read when the camera opens. To change them, give
the widget another key:

```dart
DuetCamera(key: ValueKey(showsBoth), dual: showsBoth)
```

The error of `errorBuilder` is a `PlatformException`, whose `code` is one of
`DuetErrorCode`, or a `StateError` on a device without a camera.

There is one camera session in an app. When a second `DuetCamera` appears, on a new
page for example, the first one stops, and opens again when the second one is gone.

## Your own controller

Use a `DuetCameraController` when the camera has to live outside of a widget:

```dart
final controller = DuetCameraController();
await controller.start(lens: DuetLensDirection.front);
```

`DuetCameraView(controller: controller)` shows it, with the right rotation, shape and
gestures. It takes the shape of the picture, so put it in a `Center`, or give it
`fit: DuetPreviewFit.cover` to fill the space. Call `dispose()` at the end.

The controller is a `ValueNotifier`. Its value has the state of the camera, as native
code reports it, so a recording that stopped by itself shows like any other:

```dart
ValueListenableBuilder(
  valueListenable: controller,
  builder: (context, camera, _) =>
      Text(camera.isRecording ? 'Recording' : 'Ready'),
)
```

Two helpers do what `DuetCamera` does by itself:

```dart
final lifecycle = DuetCameraLifecycle(controller: controller)..attach();
final recovery = DuetCameraRecovery(controller: controller)..start();

// at the end
lifecycle.dispose();
recovery.dispose();
```

`DuetCameraLifecycle` finishes a running recording when the app is hidden. A
recording that was started with `background` goes on.

`controller.media` is a `DuetMedia`, the API without the state. It has a few rarely
needed calls more, and it can be used alone.

## Which cameras there are

```dart
final device = await controller.queryDeviceCapabilities();
device.cameras                  // every camera
device.maxConcurrentCameras     // how many can run at once, at least 1
device.supportsDualCamera       // whether front and back can
device.supportsObjectDetection  // whether the app has a model runtime
```

This needs no permission. The number of cameras does not tell how many can run
together: a Galaxy Tab Active5 Pro has three and runs one, a Pixel 7 Pro has two and
runs both.

A device can have two cameras on one side. `lens` opens the first, and an id opens
any of them:

```dart
final fronts = device.camerasFacing(DuetLensDirection.front);
await controller.start(cameraId: fronts.last.id);
```

On Android, `physicalCameraIds` names the lenses behind one camera. They are for
information, and the system chooses between them when you zoom.

## Both cameras

`DuetCamera(dual: true)` or `controller.startDual()`. Check `supportsDualCamera`
first: `startDual` throws a `StateError` on a device that cannot, and `DuetCamera`
opens one camera. The [dual vlog](cookbook/dual_vlog.md) has the layouts and the
recording.

In a dual session, every control takes the `cameraId` it is for, and the back camera
is the default.

## Frame rate and size

```dart
DuetCamera(
  resolution: const DuetResolutionConfig(
    preset: DuetResolutionPreset.uhd2160,
    fps: 60,
  ),
)
```

A camera that cannot do this uses the closest it can. On Android, that is the next
smaller preset that both the camera and the video encoder support, and
`controller.value.textureIds` has its width and height. It changes with a flip to a
camera of another size, and the preview takes the new shape by itself.

`maxFps` of a camera tells what to expect. The rate also applies to the recording, so a
60 fps session gives a real 60 fps video. Two cameras run at 30 fps, and 120 or 240 fps
slow motion (`maxHighSpeedFps`) is not supported.

## Zoom, light, focus and exposure

```dart
await controller.setZoom(2);
await controller.setTorch(enabled: true);
await controller.setExposureOffset(-1);
await controller.setFocusPoint(const Offset(0.5, 0.5));
await controller.setFocusPoint(null);
await controller.setFocusMode(DuetFocusMode.locked);
```

Points go from 0 to 1 in the picture as you see it, and `null` is automatic again.
`controller.value.zoomRange` has the limits for a slider. The preview already has the
gestures: pinch to zoom, tap to focus, long press to lock, double tap to reset.

macOS has none of these controls.

## When the camera is taken away

Another app, the lock screen, a cable or heat can take the camera. `DuetCamera` opens
it again, and so does `DuetCameraRecovery`: it starts the preview, builds the session
again if that is not enough, and gives up after three attempts. Analysis and streaming
are yours to start again in `onRecovered`. `DuetCamera` does it for its `analysis`.

To tell the user why, listen to the reason:

```dart
controller.media.cameraUnavailableStream.listen((lost) {
  showMessage(switch (lost.reason) {
    DuetCameraLossReason.disabled => 'The camera is blocked for now',
    final reason when reason.isContention => 'Another app uses the camera',
    _ => lost.message,
  });
});
```

`disabled` means that the system does not allow the camera: the screen is locked, a
policy forbids it, or the privacy switch is on. `cameraAvailableStream` tells when the
camera is free again. On a Pixel, face unlock takes the front camera for a moment each
time the phone wakes up.

## Showing the texture yourself

`DuetCameraView` is all that most apps need. For a `Texture` of your own,
`initialize` gives you its id, and the picture has to be turned like this:

```dart
// back camera:  (sensorOrientation - displayRotation + 360) % 360
// front camera: (sensorOrientation + displayRotation) % 360, then mirrored
final turn = camera.uprightRotation(controller.value.deviceRotationDegrees);

RotatedBox(
  quarterTurns: turn ~/ 90,
  child: Texture(textureId: controller.value.textureIds!.primary),
)
```

On Android 9 and older, Flutter already turns the texture by the orientation of the
sensor. `textureIds.texturesAreUpright` is true there, and only the rotation of the
display is left to apply.
