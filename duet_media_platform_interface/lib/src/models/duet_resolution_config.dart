import 'package:duet_media_platform_interface/src/models/duet_resolution_preset.dart';
import 'package:duet_media_platform_interface/src/models/duet_stabilization_mode.dart';
import 'package:equatable/equatable.dart';

/// Resolution and frame rate configuration for a camera.
final class DuetResolutionConfig extends Equatable {
  /// Creates a [DuetResolutionConfig].
  const DuetResolutionConfig({
    this.preset = DuetResolutionPreset.fhd1080,
    this.fps = 30,
    this.stabilization = DuetStabilizationMode.auto,
  }) : assert(fps > 0, 'fps must be positive');

  /// The target resolution preset.
  final DuetResolutionPreset preset;

  /// The target frame rate in frames per second. Pinned on the camera
  /// where supported (Android AE target range / iOS frame durations).
  final int fps;

  /// Video stabilization for this camera's streams.
  final DuetStabilizationMode stabilization;

  @override
  List<Object?> get props => [preset, fps, stabilization];
}
