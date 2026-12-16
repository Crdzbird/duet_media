# Architecture

## Packages

| Package | What it has |
|---|---|
| `duet_media` | The API that apps use: `DuetMedia`, the controller, widgets, tracking, zones |
| `duet_media_platform_interface` | The Pigeon schema, the models and the Dart side of the channels |
| `duet_media_android` | Camera2 sessions, recorders, the foreground service and the C++ core |
| `duet_media_darwin` | The same for iOS and macOS with AVFoundation, and a copy of the C++ core |
| `duet_media_detection` | Optional: brings the LiteRT runtime into the app. No API |

An app depends on `duet_media` and, for object detection, on
`duet_media_detection`. The others come with `duet_media`.

## Where a frame goes

```
camera -> preview texture (Flutter draws it, no copy)
       -> recorder (video file)
       -> analysis thread -> C++ core -> AnalysisResult to Dart
       -> streaming thread -> JPEG -> StreamFrame to Dart
```

Only results, file paths and the JPEG frames an app asks for cross into Dart.
Camera work runs on its own thread or queue, analysis on another one. An analysis
or streaming thread that is still busy drops the frame and takes the next.

## The C++ core

Motion, low light, human presence and the object detector are C++ in
`duet_media_android/android/src/main/cpp`. A published package cannot use files of
another one, so `duet_media_darwin` has a copy. Edit the Android one and run
`tools/check_native_sync.sh --fix`.

The object detector calls the TensorFlow Lite C API through function pointers that
it looks up when a model loads (`tflite_runtime.cpp`). Android opens the LiteRT
library of the app. On iOS and macOS `duet_media_detection` gives the addresses.
Nothing is compiled differently without the runtime:
`supportsObjectDetection` is false and loading a model reports
`model_load_failed`.

## Changing the platform API

Edit `duet_media_platform_interface/pigeons/duet_media_api.dart`, then:

```bash
cd duet_media_platform_interface && dart run pigeon --input pigeons/duet_media_api.dart && dart format .
```

This writes the Dart, Kotlin and Swift side.

## Checks

| Script | What it does | Needs |
|---|---|---|
| `tools/check.sh` | Format, analysis, all host tests, spelling | nothing, Swift tests need a Mac |
| `tools/device_tests.sh` | Integration tests of the example | Android device or emulator |
| `tools/cocoapods_build.sh` | A new app with CocoaPods | Mac |
| `tools/detection_free_build.sh`, `tools/detection_free_ios.sh` | An app without the runtime | Android SDK, Mac |
| `tools/release_jni_check.sh` | R8 keeps the native methods | Android SDK |
| `tools/native_bench/run_android.sh`, `run_apple.sh` | Times the detector on one photo | device, or Mac |

Measurements are in [`baselines/`](../baselines). Releasing is described in
[`PUBLISHING.md`](../PUBLISHING.md).
