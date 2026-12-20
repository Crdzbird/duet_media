# 1.0.0

The first stable release. The API is the one of 0.15, and from now on only a major
version changes it in a way that breaks an app. `DuetRecordingEngine.mediaCodec` stays
experimental and may change in a minor version.

- A failed call also arrives in `errorStream` and in `lastError`. It only threw before,
  so a button that calls `startRecording` directly failed without a trace. Gestures on a
  camera that does not support them stay silent.
- `audioEnabled: false` on `DuetCamera`, `start`, `startDual` and `initialize` opens a
  camera without sound: nobody is asked for the microphone, and recordings are silent.
- A controller that was created but never opened no longer closes the camera of another
  one when it is disposed.
- New guides: [testing your app](doc/testing.md) and
  [coming from the camera package](doc/migrating.md). The README explains errors,
  permissions and where files are.
- `stopRecordingAndAwaitFile` and `stopRecordingAndAwaitFiles` fail at once when the
  recording never started, with the code and the message of the reason. They waited
  for the whole timeout before.
- Android: the preview takes the shape of the new camera after a flip, and the new size
  when a dual session goes smaller. It was stretched when the two cameras had
  different shapes.
- Android: closing a camera without a visible preview no longer crashes, and a
  resolution that the device cannot record falls back to one it can.
- Android: stopping a recording no longer crashes on phones with an old camera driver.
  The changelog of `duet_media_android` has the details.

# 0.15.0

The release that makes the plugin easy to start with.

- **`DuetCamera`** is a camera in one widget. It asks for the permission, opens the
  camera, shows it, releases it while the app is hidden, opens it again when it was
  taken away, and closes it. `dual: true` shows both cameras, and `analysis` finds
  objects and draws their boxes, also after a flip.
- **Android asks for the permissions by itself**, as iOS and macOS did. An app that
  already asks keeps working, and the plugin then asks nothing.
- **A photo or a recording right after `start` works on Android.** It waits for the
  camera now, as on iOS, and no longer fails.
- The preview has the right shape on iOS held upright, where it was stretched, and on
  both platforms after the screen turns.
- `DuetPreviewFit.cover` fills the space with the picture, in `DuetCamera`,
  `DuetCameraView` and `DuetCameraPreview`.
- `detectionModelFromAsset` gives the path of a model in the assets.
- The controller has the streams (`analysisStream`, `errorStream`, `photoStream`,
  `videoFileStream`, `infoStream`, `streamFrameStream`), `recordFor` and
  `queryDeviceCapabilities`, so `controller.media` is rarely needed. Its value has
  `isDualSession`.
- A controller no longer closes the camera of another one that was opened later. A new
  camera page used to go black when the old one closed. A controller that is disposed
  while it opens closes the camera again.
- `lastError` has the code of a failed `initialize`, and its message without the name
  of the exception.
- New README, guides, recipes and example apps. The examples do not need
  `permission_handler` now.

# 0.14.0

- No change in the code. `baselines/libraries-0.14.md` compares this version with
  0.6.0 and with `camera`, `camerawesome` and `multicamera`, and
  `tools/library_bench` repeats the comparison. Against 0.6.0, a photo during a
  gallery save takes 189 ms and not 485, a camera switch during analysis 219 ms and
  not 353, and the preview stands still for 173 ms and not 223 when a recording
  stops.

# 0.13.0

Fixes found while the earlier phases were made, most of them in pictures that were
turned or stretched.

- **The detection model sees every frame upright.** Cameras deliver frames turned
  by 90 degrees or more, and the model got them like that. EfficientDet-Lite0 gave
  a person a score of 0.0 that it gives 0.88 when the same photo is upright. Boxes
  still refer to the sensor frame, so overlays and zones need no change. A
  `detectionThreshold` that was lowered to make up for this can go up again.
- **Composite videos are upright and keep the shape of each camera** (Android).
  They were turned by 90 degrees and stretched. `pipPosition` is the corner that
  the viewer sees, side by side puts one camera above the other in a tall video,
  and the front camera is mirrored as in the preview.
- `DuetStreamFrame.rotationDegrees` includes how the screen is turned, on both
  platforms. On Android it was always the sensor orientation, so an app that added
  the rotation of the screen itself has to stop doing that. On iOS it kept the
  value from the start of the stream.
- A stream drops frames while the app is busy, and counts them in
  `droppedFrames`. Before, all of them arrived at once afterwards.
- A recording that breaks is reported with `recording_failed`, and
  `stopRecordingAndAwaitFile` fails at once. It used to wait for its timeout.
- iOS: photos taken in landscape are upright, frame rates above 30 work, and a
  recording goes on in the same file after a phone call.
- `DuetResolutionPreset.sd480` is 640 x 480 on every platform, and in Dart.
- `DuetCameraController` has `startAutoCapture`, `stopAutoCapture`,
  `setAnalysisSuspended` and `getPerfStats`. `DuetCameraValue.lastVideo` holds the
  whole `VideoFileReady`, with the poster image.
- The example shows streamed frames with `rotationDegrees` alone.

# 0.12.0

- No change in the API. `DuetMedia`, `DuetCameraController`, the preview and the
  overlays are now made of small files, one type in each.
- `DuetDetectionZone` counts its whole edge as inside, as its documentation says.
  The bottom and the left edge were outside, so a person at the bottom of the
  frame was not in a zone that ends there.
- With `enableTapToFocus: false` a tap releases the lock of a long press. Before,
  nothing could release it.
- The lock of a long press does not follow a `DuetCameraPreview` to another camera
  or controller.
- `DuetAnimatedDetectionOverlay` respects a later change of `iouThreshold` and
  `maxMisses`.
- `flipCamera()` reports every error through its future. Two of them were thrown
  at the call, where `catchError` does not see them.
- The guides are split by topic in `doc/`, and `doc/architecture.md` in the
  repository explains the code.
- The example apps are split by feature and use the controller. The
  `camera_only` example shows motion now. It listened to `detectionStream`, which
  stays empty without a model. The main example can change from one camera to two
  without a restart.

# 0.11.0

- **Breaking for apps that name the platform packages:** `duet_media_darwin`
  replaces `duet_media_ios` and `duet_media_macos`. An app that depends on
  `duet_media` from git or a path has to list `duet_media_darwin` instead of the
  two. The Dart API is the same as in 0.10.0.
- Object detection on macOS 12 and newer, with Swift Package Manager.
- Swift Package Manager is fully supported. Before, detection on iOS needed
  CocoaPods, and apps had to turn Swift Package Manager off. The
  `enable-swift-package-manager: false` setting can be removed.
- CocoaPods still works. `DUET_MEDIA_DETECTION` no longer does anything: the
  runtime is found when the app starts, not chosen during `pod install`.
- The example app closed on iOS when it asked for the camera, because its
  `Info.plist` had no usage descriptions. Fixed. The examples now use Swift
  Package Manager.

# 0.10.0

- `analysisThreads` works on Android. It had no effect before: XNNPACK always
  ran one thread. One thread is now the documented default there, so nothing
  changes unless you set it. `DuetPowerProfile.eco` uses one thread and
  `performance` uses four. Measurements are in `baselines/detection-0.10.md`.
- `DuetAnimatedDetectionOverlay` draws only when something moves or changes. It
  used to animate after every analyzed frame, also without any box, and rebuilt
  its widget on every tick.

# 0.9.0

Latency release. The API is the same as in 0.8.0. On Android, a photo no longer
waits for a video that is being saved, a camera switch is faster while analysis
runs, and the preview comes back sooner when a recording stops. Measurements are
in `baselines/latency-0.9.md`.

- `integration_test/latency_test.dart` in the example prints the times, so two
  versions can be compared on one device.

# 0.8.0

Correctness release.

- **Breaking:** `DuetFrameAnalysisConfig.camera` and `DuetStreamConfig.camera`
  are null by default, which means the active camera. Analysis of a front camera
  used to do nothing unless the camera was named. In `copyWith`, `camera` now
  takes a getter: `camera: () => DuetDetectionCamera.both`.
- Asking a single camera session to analyze the other camera sends
  `DuetErrorCode.analysisCameraUnavailable` instead of nothing.
- Detection zones can follow the preview: `DuetZoneMonitor` and `inZones` take
  `rotationDegrees` and `mirrored`. Without them, a zone drawn on an upright
  phone was compared with boxes in sensor orientation, and watched the wrong
  part of the image. The security camera recipe is corrected.

# 0.7.0

Dependency and toolchain release. The Dart API is the same as in 0.6.0.

- **Breaking:** needs Flutter 3.44 or newer (Dart 3.12) and Android minSdk 24.
- Android detection runs on LiteRT 2.4.2 (was 1.4.2). Motion, human and low
  light analysis do not use it. An app that packages a LiteRT 1.x runtime for
  another plugin still works.
- `preferredDelegate: 'nnapi'` is no longer available and behaves like null.
  LiteRT 2.x does not ship NNAPI, and it measured about ten times slower than
  XNNPACK here.
- `integration_test/detection_runtime_test.dart` in the example loads a model
  and checks that it runs. `tools/device_tests.sh` runs any of the device tests
  on a phone or an emulator.
- The example apps build with the built-in Kotlin of Android Gradle Plugin 9,
  compileSdk 37, and macOS 12.

# 0.6.0

- Every recorded file carries the microphone sound: both files of a dual
  camera recording on iOS (the front one used to be silent), and
  composited and MediaCodec engine recordings on Android (they used to
  be video-only). `audioEnabled: false` and timelapse recordings stay
  without sound.
- `VideoFileReady.hasAudio` says whether the finished file holds sound.
  See "Recording and photos" in the README.
- `example/integration_test/recording_sound_test.dart` checks the files
  on a device, apart from the plugin's own report.
- `DuetMedia.cameraUnavailableStream` and `cameraAvailableStream`, and
  `CameraUnavailable`, `CameraAvailable` and `DuetCameraLossReason`
  exported from `camera.dart`: an app can tell that the camera was taken
  away (face unlock, another app, a policy refusal while covered), show
  it, and reopen when the camera is free again. The same events still
  arrive on `errorStream` and `infoStream`, and `DuetCameraRecovery`
  treats them as before.
- Configurable live frames: `DuetStreamConfig.live` with
  `DuetLiveFrameSettings`, `DuetLiveFrameSize` and `DuetLiveAspectRatio`
  (exported from `camera.dart`) sets the size, aspect ratio and JPEG
  quality of streamed frames without changing what detection analyzes.
  `DuetStreamFrame` reports the delivered size as before, plus the
  source size and a latest-wins drop count. Callers that set nothing get
  the same frames as before. See "Live frame size" in the README.
- `integration_test/live_frame_dual_test.dart` in the example checks
  the live stream in dual camera mode on a device: both cameras, with
  analysis and a recording, and a stream that grows while recording.
- `DuetFrameAnalysisConfig.forProfile(motionThreshold: ...)` sets motion
  sensitivity on a profile-built configuration (from
  `duet_media_platform_interface`). The README describes the threshold.

Packaging release: the detection runtime becomes something an app opts
into, so a camera-only app stops paying for it.

New conveniences (Dart only, no native change):

- `DuetCameraView`: a preview that takes only a `DuetCameraController`
  and derives rotation, mirroring, zoom limits and the camera id from it.
- `DuetCameraLifecycle`: finalizes a recording and stops the preview when
  the app is hidden, and restarts the preview when it returns. Background
  recordings are left running.
- `DuetCameraController.flipCamera()`, `recordingElapsed` (pause-aware),
  `keepsRecordingInBackground`, and `DuetCameraValue.zoomRange`.
- Stream extensions: `analysisStream.forCamera`, `whereObject`,
  `withDetections`, `withMotion`, `latestEvery` and `tracked`; on tracked
  frames `entered`, `exited` and `inZones`.
- `DuetDetectionBox` geometry: `width`, `height`, `area`, `center`, `iou`
  and `toUpright`, which converts a sensor-space box to what the user
  sees.
- `DuetRecordingState` checks (`isRecording`, `isPaused`, `isPreviewing`,
  `canRecord`, `hasError`) and `DuetCameraDescription.uprightRotation` /
  `isFrontFacing`.
- `DuetIncidentRecorder` and `DuetIncident`: detections and the photos and
  clips they triggered, grouped per episode.
- `labelBuilder` on both detection overlays, for localized chip text.

Fixes from the 2026-11-10 review:

- `DuetCameraController` and `DuetCameraRecovery` keep receiving events
  after `reinitialize()`. They previously went silent, because the
  platform closed its streams on dispose (fixed in
  `duet_media_platform_interface`).
- `stopRecordingAndAwaitFile` no longer leaves an unhandled
  `TimeoutException` behind when `stopRecording` throws. New
  `stopRecordingAndAwaitFiles(count:)` returns both files of a
  dual-camera recording.
- `DuetCameraController.switchCamera` calls are serialized, and zoom,
  exposure offset and the AE/AF locks reset to the new camera's defaults.
  `reinitialize()` resets every tracked control. `dispose()` always
  reaches `super.dispose()`.
- `DuetDetectionTracker.bind` and `DuetZoneMonitor.bind` return a
  broadcast stream backed by one upstream subscription, so the tracker
  advances once per frame however many listeners there are.
- `DuetDetectionOverlay` and `DuetAnimatedDetectionOverlay` take a
  `cameraId` and compare their stream by equality, so a parent rebuild no
  longer cancels and resubscribes (which flapped `suspendWhenIdle`). The
  animated overlay now follows a replaced stream.
- Overlay labels read upright inside a rotated or mirrored
  `DuetCameraPreview`. The preview publishes its transform through the new
  `DuetPreviewOrientation` for custom overlays.
- `DuetCameraPreview` gains `minZoom` (pinch can reach below 1.0) and an
  optional `controller`, which keeps `DuetCameraValue.zoom` and the lock
  flags in step with gestures. A gesture that finishes after the preview
  is unmounted no longer invokes `onFocusPointSet` or `onLockChanged`, and
  a pending zoom is dropped instead of sent.

- **The TFLite runtime is now opt-in on Android.** `duet_media_android`
  binds the ~18 TFLite C API functions with `dlopen`/`dlsym` at
  model-load time instead of linking them, so `libduet_media_native.so`
  carries no `DT_NEEDED` on `libtensorflowlite_jni.so` and the runtime
  is a packaging decision. The new **`duet_media_detection`** package
  carries the LiteRT dependency; depend on it to get object detection.

  **Upgrading:** an app that uses `startFrameAnalysis(modelPath: ...)`
  must add `duet_media_detection` to its `dependencies`, or model
  loading will report the runtime unavailable. Nothing else changes -
  same imports, same API.

  Measured on the example app, same app built both ways: **4.27 MB
  smaller per ABI** on arm64 - exactly `libtensorflowlite_jni.so`, with
  `libduet_media_native.so` byte-identical in both. Motion, human and
  low-light analysis are untouched and keep working without the
  package.

  **iOS opts in with the same pubspec line**, but the mechanism differs:
  `TensorFlowLiteC` is a static framework, so there is no `dlopen` seam
  and the choice is made at `pod install` time -
  `duet_media_ios.podspec` looks for the provider package in the app's
  Flutter plugin symlinks, and `DUET_MEDIA_DETECTION=0|1` overrides it.
  **Changing the dependency needs a `pod install`**, not just a rebuild.
  Measured: **4.49 MB** off the `Runner` binary, 0 TFLite symbols.
  macOS has never shipped the runtime. See the README's "Detection
  runtime" section.

- **`DuetDeviceCapabilities.maxConcurrentCameras`** and
  **`.concurrentCameraSets`** (roadmap N4) - how many cameras can run at
  once, and which combinations. **Not derivable from `cameras.length`**,
  and measurably not: a Galaxy Tab Active5 Pro reports three cameras and
  a limit of 1, a Pixel 7 Pro two cameras and a limit of 2. Read this
  before offering a multi-camera mode. `supportsConcurrentCameras` is
  the boolean shorthand; `supportsDualCamera` keeps its narrower meaning
  of a front+back pair.
- **`DuetDeviceCapabilities.camerasFacing(direction)`** and
  **`DuetCameraController.start(cameraId: ...)`** (roadmap N10) - reach
  *every* camera on a side, not just the first. Devices with two front
  cameras exist, and their second one was previously invisible to any
  app that did not iterate `cameras` itself, since `frontCamera` and
  `start(lens:)` can only ever return the first. `cameraFacing` /
  `frontCamera` / `backCamera` are unchanged and now documented as the
  lossy shortcut they are.
- **`DuetCameraDescription.physicalCameraIds`** - the sensors hidden
  behind a logical multi-camera on Android. This is why a Pixel 7 Pro
  reports two cameras for four visible lenses. Not usable as a
  `cameraId`; reported so "one back camera" and "five back sensors
  presented as one" are distinguishable.
- **`DuetDeviceCapabilities.supportsObjectDetection`** - read the
  detection-free state instead of inferring it from a failed model load.
  It is a property of the *build*, not the device: on Android it reports
  whether the runtime actually resolves, so it follows the pubspec.

- The example's streaming and detection camera selectors are gated by
  what the session and device can do. `both` on a single-camera session
  streams only the active camera (the native side accepts it), and
  detection aimed at the non-active lens yields nothing at all - silent
  failures that read as broken features. The impossible choices are now
  disabled and explained with the device's own `maxConcurrentCameras`.
- **The example app now exercises the options it was missing.** A new
  sheet covers the whole `DuetStreamConfig` (camera, fps, JPEG
  quality, max width, auto-stop - streaming was hardcoded to "both
  cameras, native defaults"), automatic photo capture (timed and
  frame-interval), `recordFor`, torch, focus/exposure locking, analysis
  suspend/resume and model hot-swap. Those APIs all existed and none of
  them had any UI, which left a chunk of the plugin undemonstrated.
- The README's claim that the three-library split "changes what you
  import, not what you ship" was true in 0.5.0 and is not any more.
  Corrected, with the measured numbers.
- README rewritten around the six-package roster (it still described
  four, and omitted macOS): what each package ships, why the runtime is
  a package rather than a build flag, and - the distinction that was
  missing - that the **runtime** (~4.3-4.5 MB, from
  `duet_media_detection`) and the **model** (yours, never bundled) are
  two separate costs.
- Corrected the saving from 4.41 MB to the measured **4.27 MB** on
  Android: 4.41 came from a spike that also dropped `object_detector.cpp`,
  which the shipped runtime-bound mechanism keeps compiled. iOS's 4.49 MB
  stands - its opt-in is compile-time, so it does drop the source.
- Flutter 3.50.0: the widget libraries import
  `package:flutter/widgets.dart` instead of the deprecated
  `package:flutter/material.dart`. The package only used two Material
  color constants, so it takes no `material_ui` dependency, and the
  public API and the Flutter 3.35 floor are unchanged. The tests and the
  example app import `package:material_ui/material_ui.dart`. The example
  builds with Gradle 9.5.0, Android Gradle Plugin 9.3.1 and the Kotlin
  Gradle plugin 2.4.20 (Flutter 3.50.0 refuses anything below 9.3.1,
  9.1.1 and 2.4.10), and sets its Kotlin JVM target through
  `compilerOptions`.
- Removed the `avoid_positional_boolean_parameters` ignore above
  `DuetMedia.setTorch`; the lint does not fire there and Flutter 3.50.0
  reports the ignore as unnecessary.

# 0.5.0

Ergonomics release: same capabilities, less to learn. No breaking
changes - the combined import surface is identical to 0.4.0.

- **Split into three libraries** so the import surface matches the job:
  `package:duet_media/camera.dart` (preview, photos, recording,
  controls), `package:duet_media/detection.dart` (analysis, power
  profiles, tracking, zones, overlays), and
  `package:duet_media/duet_media.dart`, which is now exactly the two
  combined. Existing imports of `duet_media.dart` are unaffected - the
  union is identical, and a test asserts it stays that way. Note this
  changes what you import, not what you ship: the TFLite runtime is
  compiled into the platform packages either way.
- **Convenience API**, from the boilerplate this package kept making
  callers write:
  - `DuetCameraController.start()` / `.startDual()` - resolve the camera
    and begin previewing in one call, replacing the
    query-capabilities-then-search-the-list dance.
  - `DuetDeviceCapabilities.backCamera` / `.frontCamera` /
    `.cameraById()` / `.hasFrontCamera` - the `cameras.firstWhere(...)`
    every caller wrote, and safer than indexing a list whose order is
    not guaranteed.
  - `DuetMedia.stopRecordingAndAwaitFile()` and `recordFor(duration)` -
    `stopRecording()` only acks the stop; the file arrives later on the
    event stream, so getting a path meant hand-rolling a `Completer`.
  - `videoFileStream`, `photoStream`, `errorStream`, `infoStream`,
    `detectionStream` - typed streams instead of filtering
    `captureEventStream` by hand (a plain `Stream` has no `whereType`).
# 0.4.0

Sustained-power release. Every claim below carries a Pixel 7 Pro
measurement from `baselines/pixel-7-pro.md`; two proposed optimizations
were measured and rejected rather than shipped.

- **`DuetPowerProfile`** (`eco`/`balanced`/`performance`) with
  `DuetFrameAnalysisConfig.forProfile(...)`: one switch for the
  power-related knobs, since the individual settings existed but the
  good combinations did not. `eco` also biases the Android thermal
  ladder one rung earlier, so cadence is shed while the device warms
  instead of after it is hot. Explicit arguments override whatever the
  profile would have picked.
- **`initialize(previewEnabled: false)`**: analysis-only sessions, where
  the capture session never targets the preview surface so the camera
  produces only the analysis stream - for background monitoring with no
  camera UI. Android single-camera only; iOS feeds preview and analysis
  from one video output, so the flag has no effect there and says so.
- **`suspendWhenIdle`**: suspends analysis while nothing can observe it
  - no listener on `analysisStream` and no auto-actions - and resumes on
  the next subscribe. The model stays loaded, so resuming costs nothing.
  Also exposed manually as `setAnalysisSuspended`. Off by default:
  whether "nobody is listening" means "stop working" is the app's
  judgement, not the plugin's.
- **`analysisDutyCycle`**: runs analysis in bursts (e.g. 2 s in every
  10) instead of continuously, for monitoring apps where a periodic
  check suffices. Power scales with the duty ratio; the idle spans are
  genuinely blind, which is the point and is documented as such.
- **`modelOnMotionOnly`**: runs the object-detection model only on
  frames where motion was detected, with a keep-alive (default 5 s) that
  forces a periodic run so a subject arriving below the motion threshold
  is still found. While the scene is still, the previous detections are
  replayed - nothing moved, so they remain valid and overlays/trackers
  stay steady - and detection actions fire only on frames that actually
  ran inference, so a frozen scene cannot re-trigger a photo or
  recording. Measured on a Pixel 7 Pro: analysis CPU 0.76 -> 0.24 cores
  (-68%) on a static scene at unchanged analysis cadence, which is the
  same cost as running no model at all. Opt-in; default unchanged.
- `analysisThreads` caps the inference thread pool (1-8; null keeps the
  auto policy of `min(4, cores/2)`), and the README gains a "Reducing
  heat and power" section ordering the levers. Measured on a Pixel 7
  Pro: dual-camera analysis costs ~3x the CPU of single, and losing
  XNNPACK costs 4.5x - both larger effects than thread count, which was
  flat across 1-4 threads on an already-throttled device. The default
  is unchanged pending a cool-device measurement.
- Guidance, from the measurements: on a mostly-still scene
  `modelOnMotionOnly` alone costs the same as full `eco` (0.23 vs 0.20
  cores) while analysing four times as many frames, so gating alone is
  the better pick there and `eco` earns its keep on scenes that move.
  The README carries the table and the decision.
- Measured and NOT changed: the default inference thread count (CPU was
  flat across 1-4 threads on both a hot and a cool device, smaller than
  the spread between two runs of the same configuration), and the
  frame-path double copy (82 us/frame - 0.16% of the analysis budget;
  the original estimate assumed full-resolution frames, but the analysis
  reader is a fixed 320x240).

# 0.3.0

- **Background recording**: `startRecording(background:
  DuetBackgroundRecording(...))` keeps a recording running while the app
  is backgrounded. On Android this runs a foreground service with an
  ongoing notification - the only mechanism the platform allows, since
  background apps are denied the camera; the host app declares the
  foreground-service permissions (see the README). iOS cannot continue
  capture in the background at all, so an in-flight recording is
  finalized there instead, keeping the clip playable rather than losing
  it to a suspended writer.
- Fixed: `startPreview` reported an active recording as `previewing`,
  so an app calling it on resume - the natural thing to do when a
  background recording survived - saw its own live recording as
  stopped. It no longer downgrades a recording or paused state.

# 0.2.0

First published release; consolidates all pre-release work.

## Capture

- Single-camera and simultaneous dual-camera (front + back) preview and
  video recording with pause/resume; in-place front/back switching that
  resolves on the new camera's first frame.
- **Composited dual recording**: both cameras encoded into ONE file with
  picture-in-picture or side-by-side layout (Android OpenGL compositor;
  iOS pending).
- H.264 and HEVC codecs; experimental MediaCodec engine with gapless
  pause;
  timelapse recording (`timelapseSpeed`); per-recording bitrate.
- Photo capture with one-shot flash modes, automatic timed/frame-interval
  capture, configurable JPEG quality; every finalized recording ships a
  poster-frame thumbnail (`VideoFileReady.thumbnailPath`).
- High frame rate: the configured `fps` pins the sensor *and* the
  encoders, so a 60 fps session produces a genuine 60 fps file. Cameras
  report `maxFps`, plus `maxHighSpeedFps` for the slow-motion rates that
  need a dedicated high-speed session this plugin does not create.
- `saveToGallery(path, album:, latitude:, longitude:)` copies a finished
  photo or video into the device gallery and returns its identifier,
  leaving the source file in place - scoped MediaStore on Android
  (with GPS written into JPEG EXIF), PhotoKit on iOS (location attached
  to photos and videos alike). Unsupported on macOS.

## On-device detection

- TFLite object detection (uint8 and float32 models, input size read from
  the model) on a runtime each platform resolves through its own package
  manager - LiteRT on Android, `TensorFlowLiteC` on iOS; no native
  binaries are vendored and there is nothing to install by hand - with a
  delegate ladder (XNNPACK -> CPU; NNAPI opt-in),
  hot-swappable models, class allowlists, consecutive-hit filtering, and
  per-class auto-actions (photo/record/stream per detected category).
- Motion/human heuristics, low-light reporting, adaptive analysis cadence
  (`analysisLoadTarget`) and always-on perf counters (`getPerfStats`).
- Pure-Dart detection UX: stable track ids, enter/exit events, detection
  zones, and an animated bounding-box overlay.

## Platform behavior

- Thermal-adaptive degradation ladder (analysis cadence -> stream fps ->
  recording) with informational `CaptureInfo` events.
- Camera controls: torch, zoom (with smooth ramp), tap-to-focus/expose,
  AE/AF lock (long-press in the preview widget), exposure compensation,
  fps pinning, stabilization modes - capability-reported ranges included.
- `DuetCameraController` (`ValueListenable`) mirroring native lifecycle
  state, and `DuetCameraRecovery` for documented auto-recovery from
  camera loss.
- Platforms: Android (Camera2, full feature set), iOS (AVFoundation,
  dual-camera hardware validation pending), macOS (single camera,
  motion/human analysis only).
