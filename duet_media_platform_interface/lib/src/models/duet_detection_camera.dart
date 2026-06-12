/// Which camera stream(s) frame analysis runs on.
///
/// In single-camera mode, analysis runs only when the active camera's lens
/// matches ([both] always matches). In dual mode, each selected stream gets
/// its own native analyzer, and results carry the source lens so callers can
/// tell them apart.
enum DuetDetectionCamera {
  /// Analyze the back camera stream only (default).
  back,

  /// Analyze the front camera stream only.
  front,

  /// Analyze every active camera stream.
  both,
}
