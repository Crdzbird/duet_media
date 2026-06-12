# 0.1.0

Initial release.

- Single-camera and simultaneous dual-camera (front + back) preview and
  video recording with pause/resume.
- Photo capture on demand and automatic timed/frame-interval capture, with
  configurable JPEG quality.
- On-device TFLite object/person detection (`startFrameAnalysis`) with class
  allowlist, consecutive-hit filtering, per-camera targeting, and composable
  auto-actions (take photo, record video, stream frames).
- JPEG frame streaming (`startStreaming`) — manual or detection-triggered,
  per-camera tagged frames.
- Camera controls: torch, zoom, tap-to-focus, exposure point.
- Low-light reporting with configurable luminance threshold.
- Device rotation stream for upright preview rendering.
