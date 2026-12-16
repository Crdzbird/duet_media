import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes the size and quality of live frames for the host.
extension LiveFrameSettingsToApi on DuetLiveFrameSettings {
  /// This value as the host takes it.
  ApiLiveFrameConfig toApi() => ApiLiveFrameConfig(
    longEdge: size.longEdge,
    maxWidth: size.maxWidth,
    maxHeight: size.maxHeight,
    aspectRatio: aspectRatio.widthOverHeight,
    jpegQuality: jpegQuality,
  );
}
