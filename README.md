<p align="center">
  <img src="duet_media/doc/images/banner.webp" alt="duet_media: both cameras in one Flutter widget" width="100%">
</p>

A camera for Flutter apps on Android, iOS and macOS, in one widget:

```dart
DuetCamera(
  builder: (context, controller) => IconButton(
    icon: const Icon(Icons.camera_alt),
    onPressed: controller.takePicture,
  ),
)
```

It asks for the permission, opens the camera, shows it and closes it. It takes
photos, records video, runs the front and back camera together, and recognizes
objects on the device.

**[Read the guide](duet_media/README.md)** to install it and to see what it can do.

<p align="center">
  <img src="duet_media/doc/images/camera.webp" alt="One camera, recording a video" width="30%">
  <img src="duet_media/doc/images/dual.webp" alt="Both cameras, the front one in a corner" width="30%">
  <img src="duet_media/doc/images/detection.webp" alt="Boxes around a cat and a table" width="30%">
</p>

## What is in this repository

| Folder | What it is | Do I need it? |
|---|---|---|
| [duet_media](duet_media) | The plugin | Yes |
| [duet_media_detection](duet_media_detection) | The runtime for object detection | Only to detect objects |
| [duet_media_android](duet_media_android), [duet_media_darwin](duet_media_darwin) | The native code | Comes with `duet_media` |
| [duet_media_platform_interface](duet_media_platform_interface) | What the native code has to offer | Comes with `duet_media` |
| [examples](examples) | Three apps to run and to copy from | |

## Working on the plugin

```bash
tools/check.sh
```

This runs what CI runs without a device. The [architecture](doc/architecture.md)
page explains the packages, the threads and the other checks.
[Measurements](baselines) has the numbers behind the claims, and
[PUBLISHING.md](PUBLISHING.md) the steps of a release.

MIT license.
