import 'dart:math' as math;

import 'package:duet_media/src/widgets/upright_frame.dart';
import 'package:flutter/painting.dart';

/// One `label score%` chip, painted just above its detection box so that
/// it reads upright on screen whatever rotation and mirror the preview
/// applies to the overlay it is drawn in.
final class DetectionLabel {
  /// Creates a chip showing [text] on a [color] background.
  const factory DetectionLabel({
    required String text,
    required Color color,
  }) = DetectionLabel._;

  const DetectionLabel._({required this.text, required this.color});

  /// The chip text.
  final String text;

  /// The chip background, including its opacity.
  final Color color;

  static const double _padding = 4;

  static const TextStyle _style = TextStyle(
    color: Color(0xFF000000),
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );

  /// Paints the chip for [box], given in texture-space pixels, keeping it
  /// inside the displayed frame described by [frame].
  void paint(Canvas canvas, Rect box, UprightFrame frame) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _style),
      textDirection: TextDirection.ltr,
    )..layout();
    final chip = Size(
      painter.width + 2 * _padding,
      painter.height + 2 * _padding,
    );
    final display = frame.displaySize;
    final anchor = frame.toDisplayRect(box).topLeft;
    final origin = Offset(
      anchor.dx.clamp(0, math.max(0, display.width - chip.width)).toDouble(),
      (anchor.dy - chip.height)
          .clamp(0, math.max(0, display.height - chip.height))
          .toDouble(),
    );
    canvas.save();
    frame.alignCanvas(canvas, origin);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & chip, const Radius.circular(4)),
      Paint()..color = color,
    );
    painter
      ..paint(canvas, const Offset(_padding, _padding))
      ..dispose();
    canvas.restore();
  }
}
