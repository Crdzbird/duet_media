import 'package:duet_media_platform_interface/src/models/duet_resolution_config.dart';
import 'package:duet_media_platform_interface/src/models/duet_resolution_preset.dart';
import 'package:duet_media_platform_interface/src/models/duet_stabilization_mode.dart';

/// Copy support for [DuetResolutionConfig].
extension DuetResolutionConfigCopy on DuetResolutionConfig {
  /// Copies with the given fields replaced.
  DuetResolutionConfig copyWith({
    DuetResolutionPreset? preset,
    int? fps,
    DuetStabilizationMode? stabilization,
  }) => DuetResolutionConfig(
    preset: preset ?? this.preset,
    fps: fps ?? this.fps,
    stabilization: stabilization ?? this.stabilization,
  );
}
