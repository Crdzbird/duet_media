import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes a resolution for the host.
extension ResolutionConfigToApi on DuetResolutionConfig {
  /// This value as the host takes it.
  ApiResolutionConfig toApi() => ApiResolutionConfig(
    preset: ApiResolutionPreset.values.byName(preset.name),
    fps: fps,
    stabilization: stabilization.name,
  );
}
