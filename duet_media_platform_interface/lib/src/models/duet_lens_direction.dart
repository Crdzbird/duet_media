/// The direction the camera lens faces relative to the device screen.
enum DuetLensDirection {
  /// Lens faces the same direction as the device screen.
  front,

  /// Lens faces the opposite direction from the device screen.
  back,

  /// Lens is attached externally (e.g. USB camera).
  external_;
}
