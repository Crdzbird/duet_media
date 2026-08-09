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
- Background recording: a `camera|microphone` foreground service keeps a
  recording alive while the app is backgrounded (Android denies camera
  access to background apps). The plugin declares the service; the host
  app declares the `FOREGROUND_SERVICE*` permissions, so apps that never
  use the feature do not inherit a Play foreground-service declaration.
- `saveToGallery`: scoped MediaStore inserts (no storage permission on
  API 29+) with GPS written into JPEG EXIF; media-scanner fallback below
  API 29.
- Thermal-adaptive degradation of analysis cadence, stream rate and
  recording.
- NV21-to-JPEG frame streaming with buffer pooling.
- Torch, zoom, focus/exposure point controls; low-light reporting.
