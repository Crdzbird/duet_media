import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media/src/widgets/focus_ring.dart';
import 'package:duet_media/src/widgets/focus_ring_display.dart';
import 'package:duet_media/src/widgets/preview_image.dart';
import 'package:duet_media/src/widgets/preview_source.dart';
import 'package:flutter/widgets.dart';

/// The image of a preview with the focus ring on top.
final class PreviewLayers extends StatelessWidget {
  /// Creates the layers of [preview], which shows [textureId].
  const factory PreviewLayers({
    required DuetCameraPreview preview,
    required int textureId,
    required FocusRingDisplay ring,
    Key? key,
  }) = PreviewLayers._;

  const PreviewLayers._({
    required this.preview,
    required this.textureId,
    required this.ring,
    super.key,
  });

  /// The preview whose rotation, mirroring and overlay apply.
  final DuetCameraPreview preview;

  /// The texture of the camera.
  final int textureId;

  /// Where the ring is, if it shows.
  final FocusRingDisplay ring;

  @override
  Widget build(BuildContext context) {
    final position = ring.position;
    return Stack(
      fit: StackFit.expand,
      children: [
        PreviewImage(
          textureId: textureId,
          quarterTurns: preview.quarterTurns,
          mirrored: preview.mirror,
          applied: preview.appliedTransform,
          overlay: preview.overlay,
        ),
        if (position != null)
          FocusRing(position: position, animation: ring.animation),
      ],
    );
  }
}
