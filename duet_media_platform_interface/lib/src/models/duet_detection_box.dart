import 'dart:ui';

import 'package:duet_media_platform_interface/src/models/duet_detected_object.dart';
import 'package:equatable/equatable.dart';

/// One detected object with its bounding box.
///
/// Coordinates are normalized to `[0,1]` relative to the analyzed frame in
/// sensor orientation - the same space the preview texture is rendered
/// from. An overlay painted in texture space (inside the preview's
/// rotation/mirror transform, e.g. `DuetCameraPreview.overlay`) can use
/// [toRect] directly.
final class DuetDetectionBox extends Equatable {
  /// Creates a [DuetDetectionBox].
  const DuetDetectionBox({
    required this.object,
    required this.score,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
  });

  /// Category of the detected object ([DuetDetectedObject.unknown] for
  /// class ids outside the COCO taxonomy).
  final DuetDetectedObject object;

  /// Detection confidence (0.0-1.0).
  final double score;

  /// Top edge, normalized (0 = frame top).
  final double ymin;

  /// Left edge, normalized (0 = frame left).
  final double xmin;

  /// Bottom edge, normalized.
  final double ymax;

  /// Right edge, normalized.
  final double xmax;

  /// The box as a normalized [Rect] (multiply by the render size to get
  /// pixels).
  Rect get toRect => Rect.fromLTRB(xmin, ymin, xmax, ymax);

  @override
  List<Object?> get props => [object, score, ymin, xmin, ymax, xmax];
}
