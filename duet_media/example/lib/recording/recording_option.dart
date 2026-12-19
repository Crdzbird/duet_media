/// The choices for the next recording, as listed in its menu.
enum RecordingOption {
  /// About half the file size of H.264 at the same quality.
  hevc('HEVC codec'),

  /// Android only, and experimental: pausing leaves no frozen frames.
  mediaCodec('MediaCodec engine'),

  /// Plays eight times faster than real time, without sound.
  timelapse('Timelapse 8x'),

  /// Both cameras in one file, the front one in a corner.
  composite('Composite PiP', dualOnly: true),

  /// Android only: a foreground service keeps the camera when the app is
  /// hidden. iOS finishes the clip instead.
  background('Keep recording in background');

  const RecordingOption(this.label, {this.dualOnly = false});

  final String label;

  /// Whether the option needs a session with two cameras.
  final bool dualOnly;
}
