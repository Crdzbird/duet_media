# 0.1.0

Initial release.

- AVFoundation single-camera and AVCaptureMultiCamSession dual-camera
  (front + back) capture on supported devices (iOS 15+).
- Video recording with pause/resume, bitrate/duration caps, and photo
  capture during recording.
- Native TFLite frame analysis via an embedded C/C++ detection bridge
  (compiled with the pod — no external native dependency), with per-camera
  analysis, class allowlist, consecutive-hit filtering, and detection
  auto-actions.
- CVPixelBuffer-to-JPEG frame streaming off the capture queue.
- Torch, zoom, focus/exposure point controls; low-light reporting.
