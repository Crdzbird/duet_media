/// One-shot flash behavior for still captures (`takePicture`).
///
/// Independent of the torch: the torch is a continuous light toggled via
/// `setTorch`, while this fires only for the photo being taken.
enum DuetFlashMode {
  /// Never fire the flash (the default).
  off,

  /// Let the auto-exposure decide based on scene brightness.
  auto,

  /// Always fire the flash.
  always,
}
