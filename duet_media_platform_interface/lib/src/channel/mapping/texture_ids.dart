import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Reads the textures of a session.
extension TextureIdsToModel on ApiTextureIds {
  /// This value as a model.
  DuetTextureIds toModel() => DuetTextureIds(
    primary: primary,
    secondary: secondary,
    primaryOrientation: primaryOrientation ?? 0,
    secondaryOrientation: secondaryOrientation ?? 0,
    primaryWidth: primaryWidth ?? 1920,
    primaryHeight: primaryHeight ?? 1080,
    secondaryWidth: secondaryWidth ?? 1920,
    secondaryHeight: secondaryHeight ?? 1080,
    texturesAreUpright: texturesAreUpright ?? false,
  );
}
