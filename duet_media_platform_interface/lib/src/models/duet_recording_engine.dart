/// Android recording backend for `startRecording` (roadmap P3.4 spike).
enum DuetRecordingEngine {
  /// The production MediaRecorder path (the default): full-featured,
  /// including audio.
  mediaRecorder,

  /// EXPERIMENTAL: MediaCodec + MediaMuxer with per-frame timestamp
  /// control — pause is gapless (no frozen frames, no wall-clock hole).
  /// Video-only for now, single-camera sessions only (dual falls back to
  /// [mediaRecorder] with an info event). iOS ignores the engine choice:
  /// AVAssetWriter already provides equivalent control.
  mediaCodec,
}
