import 'package:flutter/widgets.dart';

/// What Flutter already did to the pixels of a texture: it turned them
/// clockwise, then mirrored them.
typedef AppliedTransform = ({int quarterTurns, bool mirrored});

/// A camera texture in the orientation of the sensor, on every device.
///
/// Android 9 and older turn the picture upright before Flutter draws it. The
/// rotation and the overlay of a preview count from the sensor, so this undoes
/// it.
final class SensorTexture extends StatelessWidget {
  /// Shows the texture with [textureId], to which [applied] already happened.
  const factory SensorTexture({
    required int textureId,
    AppliedTransform? applied,
    Key? key,
  }) = SensorTexture._;

  const SensorTexture._({required this.textureId, this.applied, super.key});

  /// The texture the camera draws to.
  final int textureId;

  /// What to undo, or null when the texture is as the sensor sees it.
  final AppliedTransform? applied;

  @override
  Widget build(BuildContext context) {
    final texture = Texture(textureId: textureId);
    final applied = this.applied;
    if (applied == null) return texture;
    return RotatedBox(
      quarterTurns: -applied.quarterTurns,
      child: applied.mirrored
          ? Transform.flip(flipX: true, child: texture)
          : texture,
    );
  }
}
