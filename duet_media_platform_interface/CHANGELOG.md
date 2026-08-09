# 0.2.0

First published release; consolidates all pre-release work.

- Platform contract for single and dual-camera capture (initialize, preview,
  recording, photos) with Pigeon-generated type-safe bindings.
- Frame-analysis contract: `DuetFrameAnalysisConfig` (model path, thresholds,
  allowlist, consecutive hits, camera target) and `DuetDetectionActions`
  (photo/recording/streaming auto-actions).
- Streaming contract: `DuetStreamConfig` and `DuetStreamFrame`.
- Camera-controls contract: torch, zoom (with ramp duration), focus and
  exposure point, focus/exposure mode locks, exposure compensation,
  flash mode, target fps and stabilization.
- Recording contract: codec, bitrate, duration cap, audio toggle,
  recording engine, timelapse speed, and composite (picture-in-picture /
  side-by-side) configuration.
- `saveToGallery(filePath, album, latitude, longitude)` for copying a
  finished capture into the device gallery.
- Background-recording contract: `DuetBackgroundRecording` (notification
  title/text/icon) on `startRecording`.
- Capability contract: per-camera zoom, exposure-compensation and frame
  rate ranges (`maxFps`, `maxHighSpeedFps`), and flash availability.
- State machine (`DuetRecordingState`), capture events, error codes, and
  low-light analysis results.
