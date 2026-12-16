import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectedObject;
import 'package:flutter/widgets.dart';

/// One box as painted this frame: interpolated rect and resolved style.
@immutable
class DuetPaintedBox {
  /// Creates a painted-box snapshot.
  const DuetPaintedBox({
    required this.trackId,
    required this.object,
    required this.score,
    required this.rect,
    required this.opacity,
    required this.color,
  });

  /// Stable track id backing this box.
  final int trackId;

  /// Detected class.
  final DuetDetectedObject object;

  /// Latest detection score.
  final double score;

  /// Normalized rect, interpolated between the previous and current frame.
  final Rect rect;

  /// Final opacity: the enter or exit fade times the score fade.
  final double opacity;

  /// Resolved box color.
  final Color color;
}
