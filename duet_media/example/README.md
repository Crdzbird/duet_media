# The full demo

Every option of `duet_media` in one app. To learn the plugin, start with the smaller
[camera_only](../../examples/camera_only).

```bash
flutter run
```

The app opens the camera with two buttons, to show both steps. The controls below the
picture are what you need while filming, and the **tune icon** has the settings.

## Where to look

`lib/app/camera_demo.dart` creates the one `DuetCameraController` and one small object
per feature.

| Folder in `lib` | Contents |
|---|---|
| `setup/` | One camera or two, and the frame rate |
| `preview/` | The picture of one or two cameras |
| `capture/` | Photo, flash, zoom, exposure, flip |
| `recording/` | Recording with its options, and the last video |
| `detection/` | Finding people, and what that triggers |
| `streaming/` | JPEG frames and their thumbnails |
| `performance/` | The measurements over the picture |
| `settings/` | The settings sheet, one part per feature |
| `benchmark/` | The benchmark behind the flask button |

Without a dual session, streaming "both" cameras gives you the one that is open, and
detection on the other side finds nothing. The app disables these choices and says
why.

## Detection model

The app downloads it (4.4 MB) the first time you start the detection:

- Model: [EfficientDet-Lite0 (int8, with metadata)](https://www.kaggle.com/models/tensorflow/efficientdet)
- Source URL: `https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/android/lite-model_efficientdet_lite0_detection_metadata_1.tflite`
- License: Apache-2.0, (c) The TensorFlow Authors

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
