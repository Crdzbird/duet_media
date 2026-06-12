# 0.1.0

Initial release.

- Camera2-based single and concurrent dual-camera (front + back) capture
  (concurrent streams require API 30+ with device support).
- MediaRecorder video recording with pause/resume, bitrate/duration caps,
  and async photo capture without preview stalls.
- Native TFLite frame analysis via guard_nest_native (JNI), with per-camera
  analysis, class allowlist, consecutive-hit filtering, and detection
  auto-actions.
- NV21-to-JPEG frame streaming with buffer pooling.
- Torch, zoom, focus/exposure point controls; low-light reporting.
