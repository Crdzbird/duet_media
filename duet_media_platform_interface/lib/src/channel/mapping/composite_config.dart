import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes the layout of a composed video for the host.
extension CompositeConfigToApi on DuetCompositeConfig {
  /// This value as the host takes it.
  ApiCompositeConfig toApi() => ApiCompositeConfig(
    layout: layout.name,
    pipPosition: pipPosition.name,
    pipFraction: pipFraction,
    frontIsMain: frontIsMain,
  );
}
