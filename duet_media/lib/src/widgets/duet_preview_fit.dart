/// How a camera image fills the space it is given.
enum DuetPreviewFit {
  /// Shows the whole image, with empty space beside it when the shapes differ.
  contain,

  /// Fills the space, and cuts off what does not fit. Photos and videos still
  /// have the whole image.
  cover,
}
