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

## The Dart side

One file holds one type, and each area of the API has its own file with the same
name in every layer:

| Area | Facade, `duet_media/lib/src/media` | Controller, `.../controller` | Channel, `duet_media_platform_interface/lib/src/channel` |
|---|---|---|---|
| Open, preview, switch, close | `media_session` | `controller_session`, `controller_start`, `controller_switch` | `channel_session` |
| Video | `media_recording`, `media_finished_files` | `controller_recording` | `channel_recording` |
| Photos and gallery | `media_photos` | `controller_photos` | `channel_photos` |
| Analysis and streaming | `media_analysis`, `media_streaming` | `controller_analysis` | `channel_analysis` |
| Zoom, torch, focus, exposure | `media_controls` | `controller_controls` | `channel_controls` |

`DuetMedia` and `DuetCameraController` are the last class of a chain with one
class per area, and not a class with mixins. With mixins a mock of them gets null
instead of the default value of an argument, so the mocks of an app would stop
matching. `duet_media/test/mock_defaults_test.dart` checks this.

`DuetCamera` (`duet_media/lib/src/widgets/camera`) is made of the public parts:
`camera_session.dart` joins a controller, the lifecycle helper and the recovery, and
`analysis_keeper.dart` starts the analysis again on another camera.

There is one native session for the whole app. `controller_ownership.dart` knows which
controller opened it last, so that a page that closes does not close the camera of the
page that replaced it.

`channel_events.dart` receives everything native code sends, and
`session_state.dart` turns it into the state of the session. `channel/mapping` has
one file per type that crosses the channel.

## The Android sessions

`SingleCameraSession` and `DualCameraSession` decide when something happens. The
classes they share do the work, so a fix in one of them is a fix in both modes:

| Class | What it does |
|---|---|
| `CameraUnit` | One camera: device, capture session, outputs |
| `PendingCommands` | Keeps a photo or a recording that comes before the camera is ready |
| `CameraOpener` | Opens a camera and waits until every open has an answer |
| `CameraControls`, `CameraControlState` | Zoom, torch, focus and exposure, also for the next session |
| `StillCapture`, `PhotoSlot` | A photo, and which image belongs to which request |
| `FrameFeed` | The one reader that analysis and streaming share, and its size |
| `SessionRecorder`, `ActiveRecording` | The phases of a recording, and its files |
| `DetectionResponder` | Photo, recording and stream after a detection |
| `DualStreamBudget` | Makes two cameras fit into what the device can stream |

Everything in a session runs on its own thread. The classes do not lock, because
only that thread calls them.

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
| `tools/library_bench/run_android.sh` | duet_media against an old version and other libraries | Android device or emulator |

An emulator reports no pair of cameras that can run together. This makes a debug
build try it anyway, which works on the Android 16 image. `tools/device_tests.sh`
does it for emulators.

```bash
adb shell setprop log.tag.DuetForceDual DEBUG
```

Measurements are in [`baselines/`](../baselines). Releasing is described in
[`PUBLISHING.md`](../PUBLISHING.md).
