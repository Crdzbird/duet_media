# 0.1.0

Initial release.

- Platform contract for single and dual-camera capture (initialize, preview,
  recording, photos) with Pigeon-generated type-safe bindings.
- Frame-analysis contract: `DuetFrameAnalysisConfig` (model path, thresholds,
  allowlist, consecutive hits, camera target) and `DuetDetectionActions`
  (photo/recording/streaming auto-actions).
- Streaming contract: `DuetStreamConfig` and `DuetStreamFrame`.
- Camera-controls contract: torch, zoom, focus point, exposure point.
- State machine (`DuetRecordingState`), capture events, error codes, and
  low-light analysis results.
