import 'package:duet_media/src/widgets/detection_mark.dart';
import 'package:duet_media/src/widgets/duet_detection_label_builder.dart';
import 'package:duet_media/src/widgets/duet_painted_box.dart';
import 'package:duet_media/src/widgets/upright_frame.dart';
import 'package:flutter/widgets.dart';

/// Paints the boxes of a `DuetAnimatedDetectionOverlay` on every tick of
/// its animation.
final class AnimatedBoxPainter extends CustomPainter {
  /// Creates a painter that repaints when [animation] ticks.
  factory AnimatedBoxPainter({
    required Listenable animation,
    required List<DuetPaintedBox> Function() boxes,
    required bool showLabels,
    required DuetDetectionLabelBuilder labelBuilder,
    required bool showTrackIds,
    required int quarterTurns,
    required bool mirrored,
  }) = AnimatedBoxPainter._;

  AnimatedBoxPainter._({
    required Listenable animation,
    required this.boxes,
    required this.showLabels,
    required this.labelBuilder,
    required this.showTrackIds,
    required this.quarterTurns,
    required this.mirrored,
  }) : super(repaint: animation);

  /// Read on every paint, so a frame of the animation costs no widget
  /// build.
  final List<DuetPaintedBox> Function() boxes;

  /// Whether each box gets a chip.
  final bool showLabels;

  /// Builds the chip text.
  final DuetDetectionLabelBuilder labelBuilder;

  /// Whether the chip also shows the track id.
  final bool showTrackIds;

  /// Clockwise quarter turns the preview applies.
  final int quarterTurns;

  /// Whether the preview flips horizontally after rotating.
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = UprightFrame(
      textureSize: size,
      quarterTurns: quarterTurns,
      mirrored: mirrored,
    );
    for (final box in boxes()) {
      DetectionMark(
        box: box.rect,
        outlineColor: box.color.withValues(alpha: box.opacity),
        labelColor: box.color.withValues(alpha: 0.85 * box.opacity),
        label: showLabels ? _labelOf(box) : null,
      ).paint(canvas, frame);
    }
  }

  String _labelOf(DuetPaintedBox box) {
    final id = showTrackIds ? ' #${box.trackId}' : '';
    return '${labelBuilder(box.object, box.score)}$id';
  }

  @override
  bool shouldRepaint(AnimatedBoxPainter oldDelegate) => true;
}
