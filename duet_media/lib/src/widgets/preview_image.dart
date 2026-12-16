import 'package:duet_media/src/widgets/duet_preview_orientation.dart';
import 'package:flutter/widgets.dart';

/// A camera texture with its overlay, rotated and mirrored together.
final class PreviewImage extends StatelessWidget {
  /// Creates the image of the texture with [textureId].
  const factory PreviewImage({
    required int textureId,
    required int quarterTurns,
    required bool mirrored,
    Widget? overlay,
    Key? key,
  }) = PreviewImage._;

  const PreviewImage._({
    required this.textureId,
    required this.quarterTurns,
    required this.mirrored,
    this.overlay,
    super.key,
  });

  /// The texture the camera draws to.
  final int textureId;

  /// Clockwise quarter turns applied to the texture.
  final int quarterTurns;

  /// Whether the image is flipped horizontally after the rotation.
  final bool mirrored;

  /// Painted over the texture, in texture space.
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final rotated = quarterTurns == 0
        ? _content
        : RotatedBox(quarterTurns: quarterTurns, child: _content);
    return mirrored ? Transform.flip(flipX: true, child: rotated) : rotated;
  }

  Widget get _content {
    final texture = Texture(textureId: textureId);
    final overlay = this.overlay;
    if (overlay == null) return texture;
    return Stack(
      fit: StackFit.expand,
      children: [
        texture,
        DuetPreviewOrientation(
          quarterTurns: quarterTurns,
          mirrored: mirrored,
          child: overlay,
        ),
      ],
    );
  }
}
