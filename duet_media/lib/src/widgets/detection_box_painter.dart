import 'package:duet_media/src/widgets/detection_mark.dart';
import 'package:duet_media/src/widgets/duet_detection_label_builder.dart';
import 'package:duet_media/src/widgets/upright_frame.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;
import 'package:flutter/widgets.dart';

/// Paints the boxes of a `DuetDetectionOverlay`.
final class DetectionBoxPainter extends CustomPainter {
  /// Creates a painter for [boxes].
  const factory DetectionBoxPainter({
    required List<DuetDetectionBox> boxes,
    required double minScore,
    required Color color,
    required bool showLabels,
    required DuetDetectionLabelBuilder labelBuilder,
    required int quarterTurns,
    required bool mirrored,
  }) = DetectionBoxPainter._;

  const DetectionBoxPainter._({
    required this.boxes,
    required this.minScore,
    required this.color,
    required this.showLabels,
    required this.labelBuilder,
    required this.quarterTurns,
    required this.mirrored,
  });

  /// The boxes of the latest result.
  final List<DuetDetectionBox> boxes;

  /// Boxes scoring below this are skipped.
  final double minScore;

  /// Outline and chip color.
  final Color color;

  /// Whether each box gets a chip.
  final bool showLabels;

  /// Builds the chip text.
  final DuetDetectionLabelBuilder labelBuilder;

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
    for (final box in boxes) {
      if (box.score < minScore) continue;
      DetectionMark(
        box: box.toRect,
        outlineColor: color,
        labelColor: color.withValues(alpha: 0.85),
        label: showLabels ? labelBuilder(box.object, box.score) : null,
      ).paint(canvas, frame);
    }
  }

  @override
  bool shouldRepaint(DetectionBoxPainter oldDelegate) =>
      oldDelegate.boxes != boxes ||
      oldDelegate.minScore != minScore ||
      oldDelegate.color != color ||
      oldDelegate.showLabels != showLabels ||
      oldDelegate.labelBuilder != labelBuilder ||
      oldDelegate.quarterTurns != quarterTurns ||
      oldDelegate.mirrored != mirrored;
}
