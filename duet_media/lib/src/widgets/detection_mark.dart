import 'package:duet_media/src/widgets/detection_label.dart';
import 'package:duet_media/src/widgets/upright_frame.dart';
import 'package:flutter/painting.dart';

/// The outline of one detection box and, when [label] is set, the chip
/// above it.
final class DetectionMark {
  /// Creates a mark around the normalized [box].
  const factory DetectionMark({
    required Rect box,
    required Color outlineColor,
    required Color labelColor,
    String? label,
  }) = DetectionMark._;

  const DetectionMark._({
    required this.box,
    required this.outlineColor,
    required this.labelColor,
    this.label,
  });

  /// The detection box, normalized to the texture.
  final Rect box;

  /// Color of the outline, including its opacity.
  final Color outlineColor;

  /// Background of the chip, including its opacity.
  final Color labelColor;

  /// The chip text, or null to draw only the outline.
  final String? label;

  /// Paints the mark on a texture-space [canvas] described by [frame].
  void paint(Canvas canvas, UprightFrame frame) {
    final size = frame.textureSize;
    final rect = Rect.fromLTRB(
      box.left * size.width,
      box.top * size.height,
      box.right * size.width,
      box.bottom * size.height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = outlineColor,
    );
    final text = label;
    if (text == null) return;
    DetectionLabel(text: text, color: labelColor).paint(canvas, rect, frame);
  }
}
