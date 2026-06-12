/// Resolution presets for video capture.
enum DuetResolutionPreset {
  /// 480p (854x480).
  sd480(854, 480),

  /// 720p (1280x720).
  hd720(1280, 720),

  /// 1080p (1920x1080).
  fhd1080(1920, 1080),

  /// 2160p / 4K (3840x2160).
  uhd2160(3840, 2160);

  const DuetResolutionPreset(this.width, this.height);

  /// The horizontal pixel count.
  final int width;

  /// The vertical pixel count.
  final int height;
}
