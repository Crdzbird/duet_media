# 1.0.0

The first stable release.

- A session that is opened with `audioEnabled: false` never asks for the microphone, and
  a recording that a detection starts is silent too.
- A failed photo has the code `PHOTO_CAPTURE_FAILED`, as on iOS, or `no_camera` when the
  camera is not open. It had the name of an exception class. Controls without a session
  say `no_camera` and not `no_session`.
- Closing a camera whose preview was never shown no longer crashes on Android 9 and
  older, and on Huawei phones with Android 10. It happened with
  `previewEnabled: false`, when the camera closed right after it opened, and when
  `initialize` ran twice in a row. After a failed `initialize`, the next one failed
  with "Unable to establish connection on channel".
- A resolution that the camera or the encoder cannot record falls back to the next
  smaller one that works. The preview opened before, but every recording failed, for
  example at 1080p with a 640x480 front camera. `DuetTextureIds` has the size in use,
  and `maxSingleResolution` only counts sizes that can be encoded.
- Stopping a recording no longer crashes on phones with an old camera driver, which
  mostly run Android 9 or older. The recorder went away while the camera still wrote its
  last frames.
- `saveToGallery` names the permission that is missing on Android 9 and older.
- A flip to a camera with another size, and a dual session that goes smaller, report the
  new size of the preview.
- A recording that is stopped before it started reports `recording_failed`. Nothing
  came before, so an app waited for a file in vain.

# 0.15.0

- The plugin asks for the camera and the microphone when the camera opens for the first
  time, and for the microphone when a recording needs it. Before, opening the camera
  failed with `permission_denied` unless the app had asked.
- Photos and recordings wait until the camera is ready. A photo right after `start`
  failed with "Camera not ready", and so did one while the analysis or a recording
  started. A recording right after `start` failed with `no_camera`.

# 0.14.0

- No changes. The version follows the other packages.

# 0.13.0

- The detection model sees frames upright.
- Composite videos are upright and keep the shape of each camera. The video waits
  up to 15 frames for the second camera, so it does not begin with half a picture.
- The preview is upright on Android 9 and older.
- Streamed frames carry the rotation that shows them upright now, not the sensor
  orientation, and are dropped while the app is busy with earlier ones.
- A failed encoder or a full disk ends a recording with `recording_failed`. The
  first frame after a pause is a key frame.
- `maxSingleResolution` is the largest size that the recorder accepts.
- Models with another number of results or classes cannot read past the end of their
  output. Model paths and messages with emoji work.

# 0.12.0

- The single and the dual camera session share the code for one camera, which
  existed twice before. The Kotlin code went from 12000 lines to 9300, and dual
  mode gets what only single mode had:
  - a zoom ramp on one camera does not stop the ramp of the other one,
  - the photo interval of an action for one class is respected,
  - the analysis frames get smaller again after a recording.
- The camera stops writing before a recorder stops. A camera that still wrote to a
  closed recorder could take seconds to come back.
- A recording that cannot be played is deleted when it stops, and a recorder is
  released when its preparation fails.
- A session without a preview does not draw one while it records.
- Dual mode can be tested on an emulator, see `doc/architecture.md`.

# 0.11.0

- No change in behavior. The C++ core is compiled the same on every platform, so
  the `GUARD_NEST_TFLITE` define is gone.

# 0.10.0

- `analysisThreads` reaches XNNPACK. Null uses one thread, as before.
- While analysis is suspended and nothing streams, the camera no longer produces
  analysis frames. Suspending and resuming do not restart the capture session.
- The composite recording reuses its vertex buffers instead of allocating four
  of them per frame.
- The native library exports only its own API, and is built without
  inexact floating point.

# 0.9.0

- Saving to the gallery has its own thread. A photo taken during a 200 MB save
  took 511 ms and now takes 190 ms.
- Switching the camera while analysis runs takes 212 ms instead of 352 ms: the
  camera that is being closed is no longer configured once more.
- The preview returns before the thumbnail of a recording is made, and photo
  files are written off the camera thread. Events still arrive in the same
  order, the file of a recording before the state that follows it.

# 0.8.0

- A recording that a detection started and that failed to start no longer keeps
  every later detection from recording.
- A recording that a detection starts has no sound when the app may not use the
  microphone. Before, it failed.
- A failed dual recording no longer leaves a timer that stops the next one.
- A capture session that cannot be configured during a recording ends it with the
  footage filmed so far, instead of losing the file.
- Switching the camera, stopping the preview or releasing the session answers a
  photo in flight at once. Before, new photos were rejected for up to 5 seconds,
  and on release the answer never came.
- Analysis of both cameras no longer leaves a thread behind each time it stops.
- Analysis and streaming default to the active camera of a single session.
- An error while the first preview starts is reported instead of crashing the app.

# 0.7.0

- **Breaking:** minSdk 24 (was 21) and Flutter 3.44 or newer.
- Uses the Kotlin support built into Android Gradle Plugin 9 instead of applying
  the Kotlin Gradle plugin, which future Flutter versions will reject. Apps that
  still set `android.builtInKotlin=false` build too.
- Binds LiteRT 2.x (`libLiteRt.so`) and falls back to the 1.x library name.
- The LiteRT C headers are part of the package, so the build no longer
  downloads and unpacks the runtime archive to compile.
- NNAPI support is removed.
- Pigeon 31, androidx.exifinterface 1.4.2, compileSdk 36, Java 17 bytecode.

# 0.6.0

- The MediaCodec engine and composited dual recordings record the
  microphone. Before, both wrote video-only files and sent an info event
  saying so. `MicrophoneEncoder` reads the microphone with `AudioRecord`
  and encodes AAC (44.1 kHz, mono, 128000 bits per second, as
  MediaRecorder does); `TrackMuxer` starts the file once both tracks
  exist, and a microphone that fails mid-recording costs the file its
  sound, never its picture.
  Sound is placed by its capture time: the camera clock is detected from
  the first frame, and `PauseWindows` drops sound captured during a pause
  and shifts the rest by the paused time before it, so sound that arrives
  late (seconds late on a loaded emulator) stays in place. JVM tests in
  `PauseWindowsTest`.
- `videoFileReady` reports `hasAudio`, read from the finished file with
  `MediaExtractor`.
- Dual camera recording with MediaRecorder already put the sound in both
  files: two recorders of one app both receive the microphone. Now
  checked on a Pixel 11 Pro XL and a Pixel 7 Pro (Android 17) by
  `example/integration_test/recording_sound_test.dart`, which also checks
  both engines with and without a pause, and a recording without sound.
  On the Pixel 7 Pro the sound of each file differed from its picture
  by no more than 50 ms in length.
- **No crash when the engine detaches during teardown.** Releasing the
  preview `SurfaceProducer` after the Flutter engine had detached threw
  RuntimeException "FlutterJNI is not attached to native" and killed the
  app: when the activity closed while capturing, and on Android 17 when
  `PackageUpdateActivity` relaunched the app with CLEAR_TASK after a
  reinstall. The release still runs (it closes the image readers first)
  and the camera is still closed by the session teardown; only that
  exception is dropped, and only once the engine has detached.
- **Typed camera loss.** `onDisconnected` and `onError` now carry a
  reason (`disconnected`, `inUse`, `maxCamerasInUse`, `disabled`,
  `deviceError`, `serviceError`). A camera the service refuses at open
  time, for example "disabled by policy" while the app is covered, used
  to surface only as a generic `operation_error` (single camera) or a
  `dual_camera_error` after the 5 s open timeout (dual); it is now a
  `camera_error` with reason `disabled` (or the matching reason),
  reported once, and the single-camera session returns to `initialized`.
- **Camera available again.** After a loss to another client
  (`disconnected`, `inUse`, `maxCamerasInUse`) the plugin watches the
  cameras through `CameraManager.AvailabilityCallback` and sends
  `cameraAvailable` for the lost camera once no camera is held by anyone,
  for example when face unlock closes the front camera. Waiting for every
  camera, not only the lost one, matters when the loss came from a
  concurrency conflict: the evicted back camera looks free while face
  unlock still holds the front one, and reopening it then would fail
  again. The watch stops once a preview or recording runs again and when
  the engine detaches.
- The loss and detach paths were run on a Pixel 7 Pro (Android 17).
  Another camera app taking the camera gives `camera_disconnected`
  with reason `disconnected`, then `cameraAvailable` about a second
  after that app closes, and the preview reopens and takes a photo.
  Starting the preview with the app in the background gives
  `camera_error` with reason `disabled`, and it starts again once the
  app is in front. Closing the activity while recording logs the dropped
  "FlutterJNI is not attached to native" release and the app does not
  crash. Face unlock on wake and the reinstall relaunch were not run.
- **Configurable live frame size.** With `DuetStreamConfig.live` set, the
  live stream is no longer limited to the 320x240 analysis frames. The
  camera's one YUV reader is sized for its bigger consumer, picked from
  the supported YUV sizes: the size that delivers the biggest frame for
  the request, preferring the sensor's ratio among equals, up to the
  session resolution's long edge (at least 640, at most 1920x1080; in
  dual mode within the camera's resolution). A second YUV output is not
  added because it does not fit next to the preview, recorder and photo
  outputs on most devices.
- Analysis keeps its size: when the reader is bigger than 320x240 the
  camera thread samples it down to 320 pixels on the long edge. On the
  emulator that costs about 0.5 ms per analyzed frame against 0.2 ms for
  the old plane copy, and analysis fps and drops did not change
  (`baselines/live-frame-size.md`).
- The streamer now takes the camera `Image` itself and does the crop,
  scale (nearest pixel, straight from the plane buffers) and JPEG
  encode on its own thread. The camera thread only parks the image in a
  one-deep slot; an image still waiting there is closed and counted as
  dropped (latest wins). This also applies without `live`, with the same
  output as before.
- A running stream changes size when `startStreaming` is called again.
  A change that needs a different reader size reconfigures the capture
  session once. Shrinking never reconfigures a running recording: the
  reader stays big until the recording stops (single camera), or until
  the next stream or analysis change after it (dual).
- Logs the camera-thread and encode-thread cost every 5 s under the tag
  `DuetLiveFrame`.
- JVM unit tests for the size arithmetic and the sampler
  (`./gradlew :duet_media_android:testDebugUnitTest` from
  `duet_media/example/android`).
- A YUV output that is replaced or dropped now stays open and drained
  until the next capture session has configured, in both the single and
  the dual session. Closing it under the live session and then
  reconfiguring twice in a row (output swap, then a recording start)
  crashed the camera HAL of a Pixel 11 Pro XL in dual mode: 5 of 5 runs
  with a 640x480 live stream and 4 of 7 with a 1280x720 one, against 0
  of 16 after the change.
- Run on a Pixel 7 Pro and a Pixel 11 Pro XL (Android 17). Single
  camera at `hd720` delivers 1280x720 from a 1280x960 output next to
  analysis and a recording, with no stream or analysis drops; the
  numbers are in `baselines/live-frame-size.md`.
- The native motion detector clamps `motionThreshold` to 0.0-1.0 and
  treats NaN as 0.05. A negative threshold used to report motion on
  every frame, still ones included, and NaN never reported motion.
  The check reads the float bits, so it still holds with the fast math
  option the Apple builds compile with.

- **Release builds keep every JNI method.** The consumer ProGuard rule
  is now a full `-keep` for `NativeDetector`. The previous
  `-keepclasseswithmembernames` let R8 remove `nDetectObjects`, which
  fails the single `RegisterNatives` call and stops
  `libduet_media_native.so` loading. Verified on a release APK by
  `tools/release_jni_check.sh` (missing before, kept after), and on a
  Pixel 7 Pro: the previous release build logs "Failed to register native
  method ... nDetectObjects" when the library loads and never binds the
  runtime; the fixed release build logs "TFLite runtime bound: yes".
- A session rebuild that lands while a recording start is pending (for
  example `startStreaming` right after `startRecording`) now rebuilds the
  recording session instead of discarding the recording, and a superseded
  configuration no longer touches the recorder or the file. Dual sessions
  gain the per-camera configuration generation the single session had.
- A camera open still in flight is tracked: `dispose`, `stopPreview` and
  `switchCamera` close the device when it arrives instead of adopting it,
  and a second `startPreview` no longer opens the camera twice. A second
  `switchCamera` fails the first reply instead of dropping it.
- The background-recording service checks the declared
  `FOREGROUND_SERVICE*` permissions before starting and catches a refused
  `startForeground`, reporting `background_recording_unavailable` instead
  of crashing. Its lifetime follows an explicit recording-ended signal
  from the session, so a failed start no longer leaves the notification
  up and `autoCapturing` no longer stops it.
- Session-configuration callbacks catch every exception, not only
  `IllegalStateException`. A `CameraAccessException` there (seen on a
  Pixel 7 Pro as `createDefaultRequest ... CAMERA_ERROR (3)` when a
  dispose raced a camera open) used to kill the app from the camera
  thread; it is now reported as `session_error`.
- A JPEG that is delivered before its capture's `onCaptureStarted` is held
  and matched instead of dropped. Both callbacks are posted to the camera
  thread from different camera-service threads and their order is not
  fixed; when the image came first the capture timed out after 5 seconds
  ("Photo capture timed out"). Measured on a Pixel 7 Pro right after a
  session start: 3 timeouts in 25 captures before, 0 in 20 after.
- Device verification (Pixel 7 Pro, Android 16): `tools/hardware_smoke.sh`
  passes, and the new `integration_test/session_races_test.dart` passes
  three runs in a row. Against the previous commit that test loses the
  recording (no file arrives) and crashes the app on dispose during an
  open. The foreground-service change has not been exercised on a
  device.

- **The TFLite runtime is no longer packaged by this package.** The
  ~18 TFLite C API functions are resolved with `dlopen`/`dlsym` at
  model-load time (`tflite_runtime.{h,cpp}`), removing the `DT_NEEDED`
  on `libtensorflowlite_jni.so`; the LiteRT `implementation` dependency
  moved to the new `duet_media_detection` package. `unpackLiteRt` stays
  - it supplies the *headers* the detector compiles against, in both
  configurations. An app that omits `duet_media_detection` ships
  4.27 MB less per ABI (arm64) - exactly the runtime - and keeps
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
  silently - that is a normal teardown, not an error. Reproduced 7/7 and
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
  compiled in - so it is honest about the packaging.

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
  4.9x single-camera to 2.3x - the floor for two cameras taking turns -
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
  access to background apps). It starts with the recording - API 31+
  refuses a camera-type foreground start from the background - and is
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
  - the AAR supplies both the headers the native build compiles against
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
