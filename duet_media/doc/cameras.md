# Cameras

[Back to the README](../README.md)

## How many cameras, and how many at once

Two different numbers, and they do not track each other:

```dart
final caps = await media.queryDeviceCapabilities();
caps.cameras.length          // how many cameras exist
caps.maxConcurrentCameras    // how many can run AT ONCE (always >= 1)
caps.concurrentCameraSets    // which combinations, where the platform says
```

Measured, to show why the second is reported separately:

| Device | `cameras.length` | `maxConcurrentCameras` |
|---|---|---|
| Galaxy Tab Active5 Pro | **3** | **1** |
| Pixel 7 Pro | 2 | 2 |

More cameras, fewer simultaneous streams. Never infer one from the
other, and never assume a device with several lenses can use them
together.

`cameras` lists **every** camera, including a second one on the same
side, which `frontCamera`/`backCamera` cannot return, since they give
you the first. Use `camerasFacing()` when the app offers a choice, and
`start(cameraId: ...)` to open a specific one:

```dart
final fronts = caps.camerasFacing(DuetLensDirection.front);
if (fronts.length > 1) {
  await controller.start(cameraId: fronts[1].id);   // the other front camera
}
```

On Android, `DuetCameraDescription.physicalCameraIds` reports the
sensors hidden behind a logical multi-camera: a Pixel 7 Pro puts five
back sensors behind camera `0`. They are informational: this plugin
cannot open an individual physical sensor.

Always check `queryDeviceCapabilities().supportsDualCamera` before using
`DualCameraMode`: the plugin throws a `PlatformException` with code
`DUAL_CAMERA_NOT_SUPPORTED` if the device cannot handle it. Object
detection has the same rule and its own flag:
`queryDeviceCapabilities().supportsObjectDetection` is false when the
app did not add `duet_media_detection`, and model loading then fails
rather than crashing.

## The controller

`DuetCameraController` is a `ValueListenable<DuetCameraValue>` that
mirrors the native session into one listenable, recording/preview flags
come from the native state stream (so auto-stops, thermal stops and
detection-triggered recordings are reflected without app bookkeeping),
capture events land as `lastError`/`lastInfo`/`lastPhotoPath`/
`lastVideoPath`/`lastVideo`, and control calls (zoom, torch, EV, locks) track their
last value:

```dart
final controller = DuetCameraController();
await controller.initialize(mode: SingleCameraMode(cameraId: back.id));
await controller.startPreview();

ValueListenableBuilder<DuetCameraValue>(
  valueListenable: controller,
  builder: (context, value, _) => Column(children: [
    if (value.textureIds != null)
      DuetCameraPreview(
        media: controller.media,
        textureIds: value.textureIds!,
      ),
    value.isRecording
        ? IconButton(
            icon: const Icon(Icons.stop),
            onPressed: controller.stopRecording,
          )
        : IconButton(
            icon: const Icon(Icons.fiber_manual_record),
            onPressed: controller.startRecording,
          ),
  ]),
);
```

`DuetMedia` is the API below the controller, also available as
`controller.media`. It can be used on its own:

```dart
import 'package:duet_media/duet_media.dart';

final media = DuetMedia();

// 1. Discover cameras and dual-camera support.
final caps = await media.queryDeviceCapabilities();
final back = caps.backCamera!;          // also: frontCamera, cameraById(id)

// 2. Initialize (single camera here; see below for dual).
final textures = await media.initialize(
  mode: SingleCameraMode(cameraId: back.id),
);

// 3. Start preview and render the texture.
await media.startPreview();
// Texture(textureId: textures.primary) in your widget tree
```

## Dual camera

```dart
if (caps.supportsDualCamera) {
  final front = caps.cameras
      .firstWhere((c) => c.lensDirection == DuetLensDirection.front);
  final textures = await media.initialize(
    mode: DualCameraMode(frontCameraId: front.id, backCameraId: back.id),
    primaryResolution:
        const DuetResolutionConfig(preset: DuetResolutionPreset.hd720),
    secondaryResolution:
        const DuetResolutionConfig(preset: DuetResolutionPreset.hd720),
  );
  await media.startPreview();
  // textures.primary (back) and textures.secondary (front)
}
```

## Frame rate

`fps` is a session-creation knob: it pins the sensor cadence (Android AE
target range, iOS frame durations) and is the rate recordings are muxed
at, so a 60 fps session produces a genuine 60 fps file rather than one
that claims 30 and plays back at half speed.

```dart
final caps = await media.queryDeviceCapabilities();
final back = caps.cameras.firstWhere(
  (c) => c.lensDirection == DuetLensDirection.back,
);

await media.initialize(
  mode: SingleCameraMode(cameraId: back.id),
  primaryResolution: DuetResolutionConfig(
    fps: (back.maxFps ?? 30) >= 60 ? 60 : 30,
  ),
);
```

Check `maxFps` first: asking for more than a camera sustains is not an
error: the platform simply keeps the rate it can deliver. `maxHighSpeedFps`
reports the device's slow-motion ceiling (120/240 on many flagships): those rates need a dedicated high-speed capture session that cannot run
the analysis stream, which this plugin does not create. Dual mode runs at
30: two concurrent streams are already at the hardware's limit.

## Camera controls

```dart
await media.setTorch(true);                 // torch on (back camera)
await media.setZoom(2.0);                   // clamped to supported range
await media.setFocusPoint(const Offset(0.5, 0.5)); // tap-to-focus (normalized)
await media.setExposurePoint(const Offset(0.5, 0.3));
await media.setFocusPoint(null);            // back to continuous AF
```

All controls accept an optional `cameraId` to target a camera in dual mode.

## Orientation

`DuetTextureIds` carries each camera's sensor orientation, and
`deviceRotationStream` emits display-rotation changes. Keep previews upright
with:

```dart
// back:  (sensorOrientation - displayRotation + 360) % 360
// front: (sensorOrientation + displayRotation) % 360, then mirror
RotatedBox(
  quarterTurns: rotationDegrees ~/ 90,
  child: Texture(textureId: textures.primary),
);
```

On Android 9 and older Flutter already turns the texture by the sensor
orientation and `textures.texturesAreUpright` is true. Leave the sensor
orientation out of the rotation there.

`DuetCameraView` does all of this for you. It reads the rotation, the lens, the
zoom range and the active camera from a `DuetCameraController` and
rebuilds when any of them changes:

```dart
DuetCameraView(
  controller: controller,
  overlay: DuetDetectionOverlay(results: controller.media.analysisStream),
)
```

The same rule is available on its own as
`camera.uprightRotation(displayRotation)` and `camera.isFrontFacing`.

## Lifecycle

```dart
await media.stopPreview();
await media.dispose(); // release everything; initialize() to reuse
```

`DuetCameraLifecycle` follows the app lifecycle for a controller: when
the app is hidden it finalizes a running recording and stops the preview,
and when the app returns it starts the preview again. A recording started
with a `background` configuration is left running.

```dart
final lifecycle = DuetCameraLifecycle(controller: controller)..attach();
// in dispose():
lifecycle.dispose();
```

## Automatic recovery

Cameras die mid-session: unplugged, claimed by another app, or shut
down by the OS under thermal pressure. The native sessions emit typed
events for all of these (`camera_disconnected`, `camera_error`,
`camera_pressure_shutdown`); `DuetCameraRecovery` turns them into the
documented reaction so your app does not need its own state machine:

```dart
final recovery = DuetCameraRecovery(
  controller: controller,
  onRecovering: (attempt) => showSnack('Reconnecting... ($attempt)'),
  // Analysis/streaming configs are app-specific, so restart them here.
  onRecovered: () => controller.startFrameAnalysis(myConfig),
  onGaveUp: (error) => showError(error.message),
)..start();
```

Each attempt tries the **soft** fix first (`startPreview`, sufficient
for Android disconnects, which drop the session to `initialized`), then
escalates to a **hard** re-initialize replaying your last `initialize`
call, with doubling backoff up to `maxAttempts`. iOS
`camera_interrupted`/`camera_runtime_error` are excluded by default,
because the platform resumes those itself.

### Why the camera went away

A lost or refused camera arrives as `CameraUnavailable`, a
`CaptureError` with a typed `reason`, and a camera that is free again
arrives as `CameraAvailable`, a `CaptureInfo`:

```dart
media.cameraUnavailableStream.listen((lost) {
  switch (lost.reason) {
    case DuetCameraLossReason.disabled:
      showCameraOff('Camera blocked while the screen is locked');
    case _ when lost.reason.isContention:
      showCameraOff('Camera in use by another app');
    case _:
      showCameraOff(lost.message);
  }
});
media.cameraAvailableStream.listen((_) => controller.startPreview());
```

`disabled` means the system refused the camera by policy: the app is
covered (keyguard, screen saver) without a camera foreground service, a
device policy disables the camera, or sensor privacy is on; reopen once
the app is visible. On Android, `CameraAvailable` follows a loss to
another client
(`disconnected`, `inUse`, `maxCamerasInUse`) once the camera service
reports the camera free; on a Pixel, face unlock opens the front camera
on every wake and closes it again after unlocking. On iOS it is sent when
a session interruption ends.
