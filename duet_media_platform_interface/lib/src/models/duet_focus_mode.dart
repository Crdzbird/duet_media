/// Focus behavior for `setFocusMode`.
enum DuetFocusMode {
  /// Continuous auto-focus (the default; also restored by a new focus
  /// point).
  auto,

  /// Hold focus at the current lens position until released.
  locked,
}
