# duet_media_example

Demonstrates the duet_media plugin: single/dual-camera preview, recording
(HEVC, timelapse, composited picture-in-picture), photos, camera controls,
on-device detection with auto-actions, and JPEG frame streaming.

## Layout

| File | Contents |
|---|---|
| `lib/main.dart` | The demo page - camera lifecycle, controls, and UI |
| `lib/options_sheet.dart` | The options sheet - streaming config, auto-capture, torch, AF/AE lock, analysis |
| `lib/benchmark.dart` | Scripted benchmark behind the flask button |
| `lib/detection_model.dart` | Downloads and caches the TFLite model |
| `lib/widgets.dart` | Presentation widgets (status bar, stream thumbnail, ...) |
| `integration_test/hardware_smoke_test.dart` | Lifecycle smoke test for real hardware |
| `integration_test/camera_topology_test.dart` | Dumps the device's camera topology (roadmap N1) |
| `integration_test/camera_enumeration_test.dart` | Concurrency limit + reaching every camera (N4/N10) |
| `integration_test/every_camera_test.dart` | Opens every reported camera in turn |

## Options sheet

The control row holds what you reach for while filming. Everything you
set up once lives behind the **tune icon** in the app bar:

| Group | Covers |
|---|---|
| **Streaming** | the whole `DuetStreamConfig` - camera (back/front/both), fps, JPEG quality, max width, and the auto-stop window. Previously hardcoded to "both cameras, native defaults" |
| **Automatic photo capture** | `TimedPhotoCapture` (every N seconds) and `FrameIntervalPhotoCapture` (every N frames) |
| **Recording** | `recordFor(duration)`, which awaits the finished *file* rather than the stop ack |
| **Camera controls** | torch, focus lock, exposure lock (`DuetFocusMode`/`DuetExposureMode`) |
| **Analysis** | suspend/resume (keeps the model loaded) and model hot-swap (`setDetectionModel`) |

Controls disable themselves when their precondition is missing - the
analysis group is greyed out until analysis is running, for instance.

### "both cameras" needs a device that can run two

The streaming and detection camera selectors are gated by what the
session and the device can actually do, because the failure modes are
otherwise silent or misleading:

| Session | `back` / `front` | `both` |
|---|---|---|
| Dual | either camera | genuinely both, frames tagged by `cameraId` |
| Single | only the ACTIVE lens - the other is refused natively with `stream_camera_unavailable` | accepted, but streams the **active camera only** |

So `both` on a single-camera session is not two cameras, and detection
aimed at the non-active lens produces no results *and no error*. Both
selectors now disable the impossible choices and say why, quoting the
device's own `maxConcurrentCameras`:

> *Single-camera session - `both` streams the back camera only, not two.
> This device runs 1 camera at a time (maxConcurrentCameras = 1), so a
> dual session is not available here at all.

A Galaxy Tab Active5 Pro reports three cameras and a limit of 1, so no
dual session exists on it at any resolution - see
`baselines/camera-topology.md`.

## Detection model

The TFLite object-detection model is **not** bundled. The first time you
toggle detection, the app downloads EfficientDet-Lite0 (~4.4 MB) into the
app-support directory and reuses it from there on:

- Model: [EfficientDet-Lite0 (int8, with metadata)](https://www.kaggle.com/models/tensorflow/efficientdet)
- Source URL: `https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/android/lite-model_efficientdet_lite0_detection_metadata_1.tflite`
- License: Apache-2.0, (c) The TensorFlow Authors

The download requires network access on first detection toggle; progress is
shown in the status line.

## Benchmark

The flask button in the app bar runs a fixed set of scenarios and prints a
machine-readable report to the log - the source of the numbers in
`baselines/`. Run it from the idle state (before initializing), on a
profile build:

```bash
flutter build apk --profile
```

Then filter the log for the report:

```bash
adb logcat -s flutter | grep DUET_BENCH
```

## Hardware smoke test

Drives the real plugin through init -> preview -> photo -> record -> gallery
save -> switch -> dispose on an attached device, asserting no capture errors:

```bash
./tools/hardware_smoke.sh
```
