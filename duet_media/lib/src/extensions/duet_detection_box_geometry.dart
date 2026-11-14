import 'dart:ui';

import 'package:duet_media/src/tracking/duet_detection_tracker.dart';
import 'package:duet_media/src/widgets/upright_frame.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;

/// Geometry helpers for a normalized [DuetDetectionBox].
extension DuetDetectionBoxGeometry on DuetDetectionBox {
  /// Normalized width.
  double get width => xmax - xmin;

  /// Normalized height.
  double get height => ymax - ymin;

  /// Normalized area (0.0 to 1.0 of the frame).
  double get area => width * height;

  /// Normalized center point.
  Offset get center => Offset((xmin + xmax) / 2, (ymin + ymax) / 2);

  /// Intersection over union with [other] (0.0 to 1.0).
  double iou(DuetDetectionBox other) => DuetDetectionTracker.iou(this, other);

  /// This box as the user sees it, given the transform the preview
  /// applies to the texture: a clockwise rotation of [rotationDegrees]
  /// and, when [mirrored], a horizontal flip.
  ///
  /// Boxes are reported in sensor orientation. Anything that reasons
  /// about "top", "bottom", "left" or "right" as seen on screen (a zone
  /// drawn over the preview, a feet-on-the-ground anchor) needs the
  /// upright box:
  ///
  /// ```dart
  /// final upright = box.toUpright(rotationDegrees: 90, mirrored: isFront);
  /// final feet = Offset(upright.center.dx, upright.ymax);
  /// ```
  DuetDetectionBox toUpright({
    required int rotationDegrees,
    bool mirrored = false,
  }) {
    final shown = UprightFrame(
      textureSize: const Size(1, 1),
      quarterTurns: rotationDegrees ~/ 90,
      mirrored: mirrored,
    ).toDisplayRect(toRect);
    return DuetDetectionBox(
      object: object,
      score: score,
      ymin: shown.top,
      xmin: shown.left,
      ymax: shown.bottom,
      xmax: shown.right,
    );
  }
}
