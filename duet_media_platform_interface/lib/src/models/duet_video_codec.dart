/// Video codec for recordings (`startRecording`).
enum DuetVideoCodec {
  /// H.264/AVC - universally playable (the default).
  h264,

  /// H.265/HEVC - roughly half the file size at equal quality. Android
  /// devices below API 24 fall back to H.264.
  hevc,
}
