import 'package:duet_media_platform_interface/src/models/duet_texture_ids.dart';

/// Copy support for [DuetTextureIds].
extension DuetTextureIdsCopy on DuetTextureIds {
  /// Copies with the given sizes replaced.
  DuetTextureIds copyWith({
    int? primaryWidth,
    int? primaryHeight,
    int? secondaryWidth,
    int? secondaryHeight,
  }) => DuetTextureIds(
    primary: primary,
    secondary: secondary,
    primaryOrientation: primaryOrientation,
    secondaryOrientation: secondaryOrientation,
    primaryWidth: primaryWidth ?? this.primaryWidth,
    primaryHeight: primaryHeight ?? this.primaryHeight,
    secondaryWidth: secondaryWidth ?? this.secondaryWidth,
    secondaryHeight: secondaryHeight ?? this.secondaryHeight,
    texturesAreUpright: texturesAreUpright,
  );
}
