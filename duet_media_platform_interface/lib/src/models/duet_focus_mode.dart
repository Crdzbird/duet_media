/// Focus behavior for `setFocusMode`.
enum DuetFocusMode {
  /// Continuous auto-focus (the default; also restored by a new focus
  /// point).
  auto,

  /// Hold focus at the current lens position until released.
  locked,
}

/// Auto-exposure behavior for `setExposureMode`.
enum DuetExposureMode {
  /// Continuous auto-exposure (the default).
  auto,

  /// Freeze exposure at its current values until released.
  locked,
}
