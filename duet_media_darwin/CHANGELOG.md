# 1.0.0

The first stable release.

- A session that is opened with `audioEnabled: false` does not use the microphone, so iOS
  shows no microphone indicator during its preview. Its recordings are silent, also those
  that a detection starts.
- Every failed call has a code from `DuetErrorCode`. Some had the text of a system error,
  and a wrong camera id is `invalid_camera_id` now, as on Android.

# 0.15.0

- iOS reports the orientation of the camera with the textures. It said 0, so a preview
  that used it was stretched on a phone held upright.

# 0.14.0

- No changes. The version follows the other packages.

# 0.13.0

- The detection model sees frames upright.
- iOS: photos taken in landscape are upright.
- iOS: frame rates above 30 choose a camera format that has them.
- iOS: a recording pauses during an interruption, such as a phone call, and goes on
  in the same file without a gap.
- iOS: the session closes when its Flutter engine goes away.
- `sd480` records 640 x 480, and the preset is applied on every start.
- Streamed frames carry the current rotation, and are dropped while the app is busy
  with earlier ones.

# 0.12.0

- No change in behavior.

# 0.11.0

- First version of this package. It replaces `duet_media_ios` and
  `duet_media_macos` and keeps their history up to 0.10.0 below (iOS). The
  Swift code that was the same in both exists once, and so does the C++ core.
- macOS: object detection with per-class actions, `setDetectionModel` and
  `getPerfStats`. These failed or returned nothing before. Analysis also respects
  `analysisLoadTarget`, the duty cycle and `modelOnMotionOnly`.
- The C++ core compiles the same with and without the detection runtime, and gets
  its functions from `duet_media_detection` when the app starts. The podspec no
  longer searches the app for that package, and `DUET_MEDIA_DETECTION` is gone.
- A `classActions` list with the same class twice closed the app. The last entry
  wins now.

# 0.10.0

- `preferredDelegate: 'cpu'` is respected. It was ignored before.
- Human detection reads the samples it needs from the camera frame. It used to
  make a gray copy of the whole frame in Swift first.
- In dual mode both cameras share one analysis queue, so two inferences no
  longer compete for the same cores.
- The native code is built without inexact floating point.

# 0.9.0

- The file of a recording is opened when the recording starts, not with the first
  frame. A folder that does not exist, or a full disk, is reported as
  `RECORDING_START_FAILED` at once instead of when the recording stops.

# 0.8.0

- The time limit of a recording no longer counts pauses.
- The timeout of an old camera switch can no longer fail a newer one, and a
  switch that another one replaces is answered.
- A camera that the session refuses leaves the previous one running. A camera
  that does not support the current preset falls back to the high preset.
- `supportsDualCamera` is true only when the device has a front and a back
  camera. It used to describe the chip alone, so the simulator, which has no
  camera, reported dual camera support.
- The configured frame rate is applied again after a camera switch.
- Starting or stopping analysis in dual mode no longer ends a manual stream.
- A photo that fails before it is processed is answered with the error.
- A recording started by a detection is also finished when the app goes to the
  background, and iOS is asked for the time to close the file.
- `suspendWhenIdle` takes effect when analysis starts suspended.
- Analysis and streaming default to the active camera of a single session.

# 0.7.0

- **Breaking:** needs Flutter 3.44 or newer.
- Pigeon 31.
- Removes a second, outdated copy of `bridge.h` that the C++ sources compiled
  against.
- The podspec version matches the package version.

# 0.6.0

- Dual camera recordings put the microphone into both files. The front
  camera's file used to be video-only because the one microphone fed the
  back file only; now each audio buffer goes to both writers.
- `videoFileReady` reports `hasAudio`: true when the writer put at least
  one microphone buffer into the file's audio track.
- `MediaFileWriter.recordsAudio(audioEnabled:timelapseSpeed:)` is the one
  rule both sessions use. `tools/swift_tests/run_tests.sh` checks the
  writer with a synthetic camera and microphone, on the Mac and, given a
  simulator id, inside an iOS simulator. Not yet run on an iPhone.
- Interruption and runtime error events carry a typed reason:
  `inUse` (another client holds the camera or microphone),
  `notAvailableInBackground` (background or several foreground apps),
  `systemPressure`, `disconnected` (device not connected) or
  `deviceError`. When an interruption ends the session sends
  `cameraAvailable` for its cameras before restarting as before. The
  mapping is checked on the host, built for Mac Catalyst, by
  `tools/swift_tests/run_tests.sh`.
- `DuetStreamConfig.live`: the streamer crops the capture buffer around
  the centre to the requested ratio and scales it down to the requested
  bound (never up), on its own encode queue. It never exceeds the
  session resolution, and a change applies to the next frame without
  touching the session. Frames report `sourceWidth`, `sourceHeight` and
  `droppedFrames`. The size arithmetic is checked on the host by
  `tools/swift_tests/run_tests.sh`. Builds; not yet run on an iPhone.
- Builds through Swift Package Manager. `CameraSessionProtocol.swift`
  used `UIImage` without importing UIKit, which CocoaPods hid behind its
  generated umbrella header, and `Package.swift` (tools version 6.1)
  compiled in Swift 6 language mode, which rejects the main-queue hops in
  `FrameStreamer.swift`. The package now selects Swift 5 mode, as the
  podspec does. Checked with an app that enables Swift Package Manager:
  `flutter build ios --simulator` failed on both and now builds.
- The native motion detector clamps `motionThreshold` to 0.0-1.0 and
  treats NaN as 0.05. A negative threshold used to report motion on
  every frame, still ones included, and NaN never reported motion.
  The check reads the float bits, so it still holds with the fast math
  option the Apple builds compile with.

- Every photo capture (manual, timed and detection-triggered) now starts
  on the session queue and is refused with `PHOTO_CAPTURE_FAILED` when
  the photo output has no enabled, active video connection.
  `AVCapturePhotoOutput.capturePhoto` raises an Objective-C exception in
  that state. Builds; not yet run on an iPhone.

- **The TFLite runtime is now opt-in.** `TensorFlowLiteC` and the
  `GUARD_NEST_TFLITE` define are declared only when the app depends on
  `duet_media_detection`; otherwise `object_detector.cpp` is excluded
  and the detection APIs report "TFLite is not linked", the
  configuration macOS already shipped. Because the framework is static
  there is no `dlopen` equivalent, so the podspec resolves this at
  `pod install` time by looking for the provider package in the app's
  `ios/.symlinks/plugins/`; `DUET_MEDIA_DETECTION=0|1` overrides the
  probe, and the chosen configuration is printed. **A dependency change
  needs a `pod install`.** Measured: 4.49 MB off the `Runner` binary and
  0 TFLite symbols.
- Reports `maxConcurrentCameras` (2 where `AVCaptureMultiCamSession`
  is supported, else 1) and an empty `concurrentCameraSets` -
  AVFoundation enumerates no camera combinations, so the count is the
  whole answer here. A third input may fit some devices' `hardwareCost`
  budget; that is unmeasured, so it is not claimed.
- Reports `supportsObjectDetection` in `queryDeviceCapabilities()`,
  read from the native bridge so it tracks how the pod was actually
  built rather than assuming.
- Fixed three pre-existing compile errors that stopped this package
  building at all: an argument passed to `startRecordingOnSessionQueue`
  that it does not accept, `setAnalysisSuspended` referring to the
  pre-rename `frameAnalyzer`/`secondaryFrameAnalyzer`, and the missing
  `tflite_runtime.h` that `object_detector.cpp` has included since the
  runtime-binding work. No behaviour changes.

# 0.5.0

- No functional changes; released in lockstep with the federated
  packages. The 0.5.0 changes are Dart-side ergonomics (a split public API and convenience helpers); nothing in this package changed.

# 0.4.0

- Motion-gated inference, duty-cycled analysis and idle suspension are
  implemented symmetrically with Android.
- `previewEnabled` is accepted and documented as a no-op: iOS feeds
  preview and analysis from one `AVCaptureVideoDataOutput`, so there is
  no separate preview stream to switch off.

# 0.3.0

- Recordings are finalized when the app enters the background: iOS
  suspends capture with no exemption available, and a writer left open
  across the suspension produces an unplayable file. Reported as a
  `recording_finalized_in_background` info event alongside the usual
  `VideoFileReady`.

# 0.2.0

First published release; consolidates all pre-release work.

- AVFoundation single-camera and AVCaptureMultiCamSession dual-camera
  (front + back) capture on supported devices (iOS 15+).
- Video recording with pause/resume, bitrate/duration caps, and photo
  capture during recording; H.264/HEVC, timelapse, and the session frame
  rate carried into the writer.
- Native TFLite frame analysis via an embedded C/C++ detection bridge
  compiled with the pod, linking the `TensorFlowLiteC` pod resolved by
  CocoaPods - with per-camera analysis, class allowlist, consecutive-hit
  filtering, and detection auto-actions.
- `saveToGallery`: PhotoKit add-only authorization
  (`NSPhotoLibraryAddUsageDescription`) with the capture location
  attached to photos and videos alike.
- CVPixelBuffer-to-JPEG frame streaming off the capture queue.
- Torch, zoom, focus/exposure point controls; low-light reporting.
