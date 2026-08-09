# duet_media_example

Demonstrates the duet_media plugin: single/dual-camera preview, recording
(HEVC, timelapse, composited picture-in-picture), photos, camera controls,
on-device detection with auto-actions, and JPEG frame streaming.

## Layout

| File | Contents |
|---|---|
| `lib/main.dart` | The demo page — camera lifecycle, controls, and UI |
| `lib/benchmark.dart` | Scripted benchmark behind the flask button |
| `lib/detection_model.dart` | Downloads and caches the TFLite model |
| `lib/widgets.dart` | Presentation widgets (status bar, stream thumbnail, …) |
| `integration_test/hardware_smoke_test.dart` | Lifecycle smoke test for real hardware |

## Detection model

The TFLite object-detection model is **not** bundled. The first time you
toggle detection, the app downloads EfficientDet-Lite0 (≈4.4 MB) into the
app-support directory and reuses it from there on:

- Model: [EfficientDet-Lite0 (int8, with metadata)](https://www.kaggle.com/models/tensorflow/efficientdet)
- Source URL: `https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/android/lite-model_efficientdet_lite0_detection_metadata_1.tflite`
- License: Apache-2.0, © The TensorFlow Authors

The download requires network access on first detection toggle; progress is
shown in the status line.

## Benchmark

The flask button in the app bar runs a fixed set of scenarios and prints a
machine-readable report to the log — the source of the numbers in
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

Drives the real plugin through init → preview → photo → record → gallery
save → switch → dispose on an attached device, asserting no capture errors:

```bash
./tools/hardware_smoke.sh
```
