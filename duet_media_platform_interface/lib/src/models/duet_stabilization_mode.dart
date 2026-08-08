/// Video stabilization behavior, configured per camera at initialize time
/// via `DuetResolutionConfig.stabilization`.
enum DuetStabilizationMode {
  /// No stabilization.
  off,

  /// Standard stabilization.
  standard,

  /// iOS cinematic stabilization (greater crop and latency for smoother
  /// footage). Android has no cinematic tier; it maps to standard.
  cinematic,

  /// Let the platform pick (the default, and the historical behavior).
  auto,
}
