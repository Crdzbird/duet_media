import 'dart:ui';

import 'package:duet_media/src/tracking/duet_zone_anchor.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;

/// A named region of interest, as a polygon of normalized coordinates.
///
/// Draw it as the user sees the preview: `(0, 0)` is the top left corner
/// of the upright image. A [DuetDetectionBox] is in sensor orientation
/// instead, so give `DuetZoneMonitor` the rotation and mirroring of the
/// preview.
class DuetDetectionZone {
  /// Creates a zone from a polygon (3+ vertices, implicitly closed).
  DuetDetectionZone({required this.name, required this.polygon})
    : assert(polygon.length >= 3, 'a zone needs at least 3 vertices');

  /// Creates an axis-aligned rectangular zone.
  DuetDetectionZone.rect({required this.name, required Rect rect})
    : polygon = [
        rect.topLeft,
        rect.topRight,
        rect.bottomRight,
        rect.bottomLeft,
      ];

  /// Identifies the zone in events (unique per monitor).
  final String name;

  /// Normalized vertices (0..1), implicitly closed.
  final List<Offset> polygon;

  /// Whether [point] lies inside the polygon or on its edge.
  ///
  /// The edge counts so that a zone along the frame border also has the boxes
  /// that touch the border. Uses even-odd ray casting.
  bool contains(Offset point) {
    var inside = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final a = polygon[i];
      final b = polygon[j];
      if (_isOnEdge(point, a, b)) return true;
      final crosses = (a.dy > point.dy) != (b.dy > point.dy);
      if (!crosses) continue;
      final xAtY = (b.dx - a.dx) * (point.dy - a.dy) / (b.dy - a.dy) + a.dx;
      if (point.dx < xAtY) inside = !inside;
    }
    return inside;
  }

  static bool _isOnEdge(Offset point, Offset a, Offset b) {
    final edge = b - a;
    final toPoint = point - a;
    final cross = edge.dx * toPoint.dy - edge.dy * toPoint.dx;
    if (cross.abs() > 1e-9) return false;
    return Rect.fromPoints(a, b).inflate(1e-9).contains(point);
  }

  /// Whether the [anchor] point of [box] lies inside the zone. Both must
  /// be in the same orientation, see `DuetDetectionBoxGeometry.toUpright`.
  bool containsBox(
    DuetDetectionBox box, {
    DuetZoneAnchor anchor = DuetZoneAnchor.bottomCenter,
  }) => contains(_anchorPoint(box, anchor));

  static Offset _anchorPoint(DuetDetectionBox box, DuetZoneAnchor anchor) =>
      switch (anchor) {
        DuetZoneAnchor.center => Offset(
          (box.xmin + box.xmax) / 2,
          (box.ymin + box.ymax) / 2,
        ),
        DuetZoneAnchor.bottomCenter => Offset(
          (box.xmin + box.xmax) / 2,
          box.ymax,
        ),
      };
}
