# 0.10.0

- Human detection reads the samples it needs from the camera frame. It used to
  make a gray copy of the whole frame in Swift first.
- The native code is built without inexact floating point.

# 0.9.0

- The file of a recording is opened when the recording starts, not with the first
  frame, so a failure is reported at once instead of when the recording stops.

# 0.8.0

- The time limit of a recording no longer counts pauses.
- The timeout of an old camera switch can no longer fail a newer one, and a
  camera that the session refuses leaves the previous one running.
- A photo that fails before it is processed is answered with the error.
- `suspendWhenIdle` takes effect when analysis starts suspended.
- Analysis and streaming default to the active camera of a single session.

# 0.7.0

- **Breaking:** needs Flutter 3.44 or newer.
- Pigeon 31.
- The podspec version matches the package version.

# 0.6.0

- `videoFileReady` reports `hasAudio`, as on iOS, and the writer uses the
  same `recordsAudio` rule. Its sound checks run in
  `tools/swift_tests/run_tests.sh`.
- Regenerated Pigeon code for `ApiCaptureEvent.reason`. macOS sends no
  camera loss reasons yet.
- `DuetStreamConfig.live`, with the same crop and scale as iOS (the
  streamer and geometry sources are copies of the iOS ones, checked by
  `tools/swift_tests/run_tests.sh`).
- The native motion detector clamps `motionThreshold` to 0.0-1.0 and
  treats NaN as 0.05. A negative threshold used to report motion on
  every frame, still ones included, and NaN never reported motion.
  The check reads the float bits, so it still holds with the fast math
  option the Apple builds compile with.

- Fixed a compile break: `detector_load_model` takes a thread count since
  the P3.6 change and the macOS analyzer still passed three arguments.
  `flutter build macos` is now part of CI.
- Photo captures start on the session queue and are refused with
  `PHOTO_CAPTURE_FAILED` when the photo output has no enabled, active
  video connection, matching iOS.

- Reports `maxConcurrentCameras: 1` and an empty
  `concurrentCameraSets`: `AVCaptureMultiCamSession` is iOS-only.
- Reports `supportsObjectDetection: false` in
  `queryDeviceCapabilities()`. macOS has never compiled the object
  detector, so this states the long-standing behaviour rather than
  changing it.

# 0.5.0

- No functional changes; released in lockstep with the federated
  packages. The 0.5.0 changes are Dart-side ergonomics (a split public API and convenience helpers); nothing in this package changed.

# 0.4.0

- Idle analysis suspension is implemented; the remaining power knobs are
  Android-specific. Released in lockstep with the federated packages.

# 0.3.0

- No functional changes; released in lockstep with the federated
  packages. Background recording is an Android concern — macOS does not
  revoke camera access from an unfocused app, so a recording already
  continues and there is nothing to arrange.

# 0.2.0

First published release; consolidates all pre-release work.

- AVFoundation single-camera capture on macOS 10.15+: preview via a Flutter
  texture, photo capture, and video recording with pause/resume.
- In-place camera switching between attached cameras (built-in and USB
  webcams).
- Native motion + human frame analysis via the embedded C/C++ detection
  bridge (compiled with the pod — no external native dependency).
- CVPixelBuffer-to-JPEG frame streaming off the capture queue.
- Reduced scope vs iOS/Android: no dual camera, no TFLite object detection
  (no LiteRT/TensorFlowLiteC distribution targets macOS — detection APIs
  report that the runtime is not linked), no gallery save, and no
  torch/zoom/focus/exposure controls (macOS hardware has none). See the
  README for the full support table.
