# duet_media

A Flutter camera plugin for Android, iOS and macOS: preview, photos, video with
sound, the front and back camera at the same time, and on-device motion and object
detection that can take a photo or start a recording by itself.

```dart
import 'package:duet_media/duet_media.dart';

final controller = DuetCameraController();
await controller.start();
// DuetCameraView(controller: controller) shows the preview.
final photo = await controller.takePicture();
```

## Where to look

- [Package README](duet_media/README.md): installation, quick start and the guides.
- [Examples](examples/README.md): a small camera app, the same app with detection,
  and the full demo.
- [Architecture](doc/architecture.md): the packages, what runs on which thread, and
  the scripts that check a change.
- [Measurements](baselines) and the [current plan](doc/plan-2026-12.md).

## Platforms

| | Android 7+ (API 24) | iOS 15+ | macOS 10.15+ |
|---|---|---|---|
| Preview, photos, video | Yes | Yes | Yes |
| Two cameras at once | Android 11+, some devices | iPhone XS/XR or newer | No |
| Motion, human and low-light analysis | Yes | Yes | Yes |
| Object detection | With `duet_media_detection` | With `duet_media_detection` | With `duet_media_detection`, macOS 12+ |
| JPEG frame streaming | Yes | Yes | Yes |
| Torch, zoom, focus, exposure | Yes | Yes | No |

## Working on the plugin

```bash
tools/check.sh
```

runs what CI runs without a device. The
[architecture page](doc/architecture.md#checks) lists the other checks.

MIT license.
