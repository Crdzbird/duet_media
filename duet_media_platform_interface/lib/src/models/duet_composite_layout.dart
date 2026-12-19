/// Layout for a composited dual recording (`DuetCompositeConfig.layout`).
enum DuetCompositeLayout {
  /// One camera fills the canvas; the other renders as a corner inset.
  pictureInPicture,

  /// Vertical split: each camera fills half the canvas.
  sideBySide,
}
