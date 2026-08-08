# 0.1.0

Initial release.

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

## On-device detection

- TFLite object detection (uint8 and float32 models, input size read from
  the model) with a delegate ladder (XNNPACK → CPU; NNAPI opt-in),
  hot-swappable models, class allowlists, consecutive-hit filtering, and
  per-class auto-actions (photo/record/stream per detected category).
- Motion/human heuristics, low-light reporting, adaptive analysis cadence
  (`analysisLoadTarget`) and always-on perf counters (`getPerfStats`).
- Pure-Dart detection UX: stable track ids, enter/exit events, detection
  zones, and an animated bounding-box overlay.

## Platform behavior

- Thermal-adaptive degradation ladder (analysis cadence → stream fps →
  recording) with informational `CaptureInfo` events.
- Camera controls: torch, zoom (with smooth ramp), tap-to-focus/expose,
  AE/AF lock (long-press in the preview widget), exposure compensation,
  fps pinning, stabilization modes — capability-reported ranges included.
- `DuetCameraController` (`ValueListenable`) mirroring native lifecycle
  state, and `DuetCameraRecovery` for documented auto-recovery from
  camera loss.
- Platforms: Android (Camera2, full feature set), iOS (AVFoundation,
  dual-camera hardware validation pending), macOS (single camera,
  motion/human analysis only).
