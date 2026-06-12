import 'package:duet_media_platform_interface/src/models/duet_resolution_preset.dart';
import 'package:equatable/equatable.dart';

/// Resolution and frame rate configuration for a camera.
final class DuetResolutionConfig extends Equatable {
  /// Creates a [DuetResolutionConfig].
  const DuetResolutionConfig({
    this.preset = DuetResolutionPreset.fhd1080,
    this.fps = 30,
  });

  /// The target resolution preset.
  final DuetResolutionPreset preset;

  /// The target frame rate in frames per second.
  final int fps;

  @override
  List<Object?> get props => [preset, fps];
}
