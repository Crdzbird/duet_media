# Examples

Three apps, deliberately different shapes.

| | Imports | Depends on `duet_media_detection` | arm64 native payload |
|---|---|---|---|
| [`camera_only/`](camera_only) | `camera.dart` + `detection.dart` | **No** | **16,731,728 B** |
| [`detection/`](detection) | `camera.dart` + `detection.dart` | **Yes** | 21,206,976 B |
| [`../duet_media/example/`](../duet_media/example) | `duet_media.dart` | Yes | — |

The first two are a matched pair: the same plugin, the same imports, one
dependency apart. Everything else — the 4.27 MB, the capability flag,
what still works and what stops — follows from that one line. The third
is the full kitchen sink (dual camera, compositing, recording engines,
timelapse, streaming, the benchmark harness) and is the one pub.dev
shows.

## `camera_only` — the smaller half

A camera app with **no detection runtime**: preview, photos, recording,
flip, and live motion analysis.

The point it makes is one most integrations get wrong. It imports
`detection.dart` and still ships no runtime, because
**the import is not what shrinks the binary — the pubspec is.** It also
runs frame analysis without a model, which is the other half of the same
confusion: motion, the human heuristic and low-light reporting are plain
C++ in the platform packages and never call TFLite.

The runtime card shows `supportsObjectDetection = false` while live
motion numbers tick beside it.

```bash
cd camera_only && flutter run
```

## `detection` — the model at work

The same camera, plus `duet_media_detection` in the pubspec. That single
line is the entire integration: nothing is imported from that package,
because it has no Dart API.

What it demonstrates beyond the camera app:

- **Model from a file path**, downloaded on first use rather than
  bundled — and only after `supportsObjectDetection` says a load can
  succeed, so a detection-free build never spends the bandwidth.
- **Animated bounding boxes** over the preview, tracked between analyzed
  frames — which matters when a power profile analyses at 4 fps.
- **A class allowlist and a consecutive-hit filter**, so "a person,
  really" is distinguishable from one noisy inference. The allowlist is
  applied natively, so filtered classes never cross the channel.
- **Auto-actions** — the plugin taking the photo itself on detection,
  debounced, arriving on the ordinary photo stream.
- **Power profiles**, switchable live: `startFrameAnalysis` on a running
  analyzer reconfigures in place without reloading the model.
- **Live perf stats** — analysed fps, inference ms, active delegate,
  effective skip — so the cost is visible rather than assumed.

```bash
cd detection && flutter run
```

## The measurement

Both apps built release, `--target-platform android-arm64`:

```
camera_only  lib/arm64-v8a  16,731,728 B   (no libtensorflowlite_jni.so)
detection    lib/arm64-v8a  21,206,976 B   (+ libtensorflowlite_jni.so, 4,475,248 B)
```

`libduet_media_native.so` is **byte-identical** in both (430,008 B) —
the plugin's own C++, object detector included, is compiled either way.
On Android the runtime is bound with `dlopen` at model-load time, so the
opt-in moves the runtime and nothing else. iOS saves a little more
(4.49 MB) because its opt-in is compile-time and drops
`object_detector.cpp` too.

To reproduce, or to see the flag flip on a device:

```bash
../tools/detection_free_build.sh        # Android APK: 0 tensorflowlite entries
../tools/detection_free_ios.sh          # iOS binary: 0 TFLite symbols
../tools/detection_capability_check.sh  # device: the flag follows the pubspec
```
