# Examples

| App | Shows | Start reading at |
|---|---|---|
| [camera_only](camera_only) | Photo, video, flip, both cameras and motion | `lib/camera_page_state.dart` |
| [detection](detection) | Boxes around objects, automatic photos, battery profiles | `lib/detection_page_state.dart` |
| [The full demo](../duet_media/example) | Every option, and the benchmark | `lib/app/camera_demo.dart` |

Start with `camera_only`:

```bash
cd camera_only && flutter run
```

The first two are the same camera. The difference is one line in `pubspec.yaml`:
`detection` depends on `duet_media_detection`, which adds the model runtime. It has no
Dart code, so nothing imports it. Importing `detection.dart` adds nothing to an app,
and motion analysis works in both.

| Release build, arm64 | camera_only | detection |
|---|---|---|
| `libLiteRt.so` | absent | 5.9 MB |
| `supportsObjectDetection` | false | true |

These scripts check it:

```bash
../tools/detection_free_build.sh
```

```bash
../tools/detection_free_ios.sh
```

```bash
../tools/detection_capability_check.sh
```
