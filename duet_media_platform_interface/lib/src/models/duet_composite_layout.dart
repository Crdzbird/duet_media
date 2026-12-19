/// Layout for a composited dual recording (`DuetCompositeConfig.layout`).
enum DuetCompositeLayout {
  /// One camera fills the canvas; the other renders as a corner inset.
  pictureInPicture,

  /// Each camera fills half of the video: side by side in a wide video, one
  /// above the other in a tall one. A half loses the edges of its picture.
  sideBySide,
}
