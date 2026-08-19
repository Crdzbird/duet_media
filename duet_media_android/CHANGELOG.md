# 0.6.0 (unreleased)

- **The TFLite runtime is no longer packaged by this package.** The
  ~18 TFLite C API functions are resolved with `dlopen`/`dlsym` at
  model-load time (`tflite_runtime.{h,cpp}`), removing the `DT_NEEDED`
  on `libtensorflowlite_jni.so`; the LiteRT `implementation` dependency
  moved to the new `duet_media_detection` package. `unpackLiteRt` stays
  — it supplies the *headers* the detector compiles against, in both
  configurations. An app that omits `duet_media_detection` ships
  4.27 MB less per ABI (arm64) — exactly the runtime — and keeps
  motion/human/low-light analysis.
- **Fixed: a camera switch could report a spurious
  `session_error: Session closed: CameraDevice was already closed`.**
  `createCaptureSession` is asynchronous, so a capture session's
  `onConfigured` can land after a switch has already closed that camera.
  The callback adopted the dead session as the current one and surfaced
  the resulting `IllegalStateException` to the app; a stale
  `onConfigureFailed` could also fail the pending switch to the *new*
  camera and blame the wrong camera id. Configurations now carry a
  generation, and a superseded one closes its session and returns
  silently — that is a normal teardown, not an error. Reproduced 7/7 and
  fixed 8/8 on a Galaxy Tab Active5 Pro; see
  `baselines/camera-topology.md`.
- `queryDeviceCapabilities()` now reports the FULL
  `getConcurrentCameraIds()` set list and a `maxConcurrentCameras`
  count, instead of only scanning it for a front+back pair, plus each
  logical multi-camera's `physicalCameraIds`. A device can allow
  `{0,1}` and `{0,2}` without allowing `{1,2}`, and no app could
  reconstruct that from a boolean.
- Reports `supportsObjectDetection` in `queryDeviceCapabilities()`,
  from a new `nObjectDetectionAvailable` JNI entry point. The value is
  whether the runtime resolves at runtime, not whether the code path was
  compiled in — so it is honest about the packaging.

# 0.5.0

- No functional changes; released in lockstep with the federated
  packages. The 0.5.0 changes are Dart-side ergonomics (a split public API and convenience helpers); nothing in this package changed.

# 0.4.0

- The `eco` power profile biases the thermal ladder one rung earlier
  (analysis cadence and stream fps), degrading while the device warms
  rather than once it is hot.
- Dual-camera analysis now serializes both analyzers onto one worker
  thread instead of running two 4-thread XNNPACK pools against 8 cores.
  Measured on a Pixel 7 Pro: per-inference latency in dual dropped from
  4.9x single-camera to 2.3x — the floor for two cameras taking turns —
  and dropped frames fell from ~19% to 3-9%. Each camera keeps its own
  detector context, since motion detection compares consecutive frames
  of the same camera.
- Motion-gated inference, duty-cycled analysis, idle suspension, an
  inference thread cap, and analysis-only sessions
  (`previewEnabled: false`), where the capture session drops the preview
  target so the camera produces only the analysis stream.

# 0.3.0

- Background recording: a `camera|microphone` foreground service keeps a
  recording alive while the app is backgrounded (Android denies camera
  access to background apps). It starts with the recording — API 31+
  refuses a camera-type foreground start from the background — and is
  retired on every exit path, including the `maxDuration` auto-stop and
  thermal shutdown, so the notification cannot outlive the camera. The
  plugin declares the service; the host app declares the
  `FOREGROUND_SERVICE*` permissions, so apps that never use the feature
  do not inherit a Google Play foreground-service declaration.

# 0.2.0

First published release; consolidates all pre-release work.

- Camera2-based single and concurrent dual-camera (front + back) capture
  (concurrent streams require API 30+ with device support).
- MediaRecorder video recording with pause/resume, bitrate/duration caps,
  and async photo capture without preview stalls; H.264/HEVC, timelapse,
  and configurable capture frame rate (60 fps where the camera reports
  it via `maxFps`).
- Experimental MediaCodec+MediaMuxer recording engine with gapless
  pause, and an OpenGL compositor that encodes both cameras into one
  picture-in-picture or side-by-side file.
- Native TFLite frame analysis (JNI) against the LiteRT runtime
  (`com.google.ai.edge.litert`), resolved by Gradle rather than vendored
  — the AAR supplies both the headers the native build compiles against
  and the runtime packaged into the APK. Override `litertVersion` from
  your root Gradle file to align it with another TFLite dependency.
  Per-camera analysis, class allowlist, consecutive-hit filtering, and
  detection auto-actions.
- `saveToGallery`: scoped MediaStore inserts (no storage permission on
  API 29+) with GPS written into JPEG EXIF; media-scanner fallback below
  API 29.
- Thermal-adaptive degradation of analysis cadence, stream rate and
  recording.
- NV21-to-JPEG frame streaming with buffer pooling.
- Torch, zoom, focus/exposure point controls; low-light reporting.
