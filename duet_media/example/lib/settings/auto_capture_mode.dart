/// What triggers an automatic photo.
enum AutoCaptureMode {
  /// A photo every few seconds.
  timed('every N sec'),

  /// A photo every few camera frames.
  frameInterval('every N frames');

  const AutoCaptureMode(this.label);

  final String label;
}
