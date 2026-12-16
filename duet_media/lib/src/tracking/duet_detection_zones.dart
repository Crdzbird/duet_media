import 'dart:async';
import 'dart:ui';

import 'package:duet_media/src/extensions/duet_detection_box_geometry.dart';
import 'package:duet_media/src/tracking/duet_detection_tracker.dart';
import 'package:duet_media/src/tracking/shared_mapped_stream.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;

/// Where inside a detection box the zone test is anchored.
enum DuetZoneAnchor {
  /// Geometric center of the box.
  center,

  /// Middle of the bottom edge — the convention for people/vehicles,
  /// where "in the zone" means standing on it, not overlapping it (a
  /// person's head crossing a doorway zone should not count).
  bottomCenter,
}

/// A named region of interest, as a polygon of normalized coordinates.
///
/// Draw it as the user sees the preview: `(0, 0)` is the top left corner of the
/// upright image. A [DuetDetectionBox] is in sensor orientation instead, so
/// give `DuetZoneMonitor` the rotation and mirroring of the preview.
class DuetDetectionZone {
  /// Creates a zone from a polygon (3+ vertices, implicitly closed).
  DuetDetectionZone({required this.name, required this.polygon})
    : assert(polygon.length >= 3, 'a zone needs at least 3 vertices');

  /// Convenience axis-aligned rectangular zone.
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

  /// Whether [point] lies inside the polygon (even-odd ray casting;
  /// points exactly on an edge count as inside for the common case of
  /// zones flush with the frame border).
  bool contains(Offset point) {
    var inside = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final a = polygon[i];
      final b = polygon[j];
      final crosses = (a.dy > point.dy) != (b.dy > point.dy);
      if (crosses) {
        final xAtY = (b.dx - a.dx) * (point.dy - a.dy) / (b.dy - a.dy) + a.dx;
        if (point.dx <= xAtY) inside = !inside;
      }
    }
    return inside;
  }

  /// Whether [box]'s [anchor] point lies inside the zone. Both must be in the
  /// same orientation, see `DuetDetectionBoxGeometry.toUpright`.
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

/// Zone-crossing event.
sealed class DuetZoneEvent {
  const DuetZoneEvent._(this.zone, this.trackId);

  /// The zone crossed.
  final DuetDetectionZone zone;

  /// Stable id of the crossing track (from `DuetDetectionTracker`).
  final int trackId;
}

/// A tracked object's anchor moved into [zone].
final class DuetZoneEntered extends DuetZoneEvent {
  /// Creates a zone-entered event.
  const DuetZoneEntered({
    required DuetDetectionZone zone,
    required this.detection,
  }) : super._(zone, 0);

  /// The detection that entered (its trackId identifies the object).
  final DuetTrackedDetection detection;

  @override
  int get trackId => detection.trackId;
}

/// A tracked object left [zone] — by moving out of it or by leaving the
/// frame entirely.
final class DuetZoneExited extends DuetZoneEvent {
  /// Creates a zone-exited event.
  const DuetZoneExited({required DuetDetectionZone zone, required int trackId})
    : super._(zone, trackId);
}

/// Per-frame zone snapshot: which tracked detections are in each zone,
/// plus the crossing events this frame produced.
class DuetZoneFrame {
  /// Creates a zone frame.
  const DuetZoneFrame({required this.occupancy, required this.events});

  /// Zone name -> detections currently inside it.
  final Map<String, List<DuetTrackedDetection>> occupancy;

  /// Zone enter/exit events produced by this frame.
  final List<DuetZoneEvent> events;
}

/// Turns tracked frames into zone occupancy and crossing events
/// (roadmap F2.3). Composes with `DuetDetectionTracker`:
///
/// ```dart
/// final tracker = DuetDetectionTracker();
/// final zones = DuetZoneMonitor(
///   rotationDegrees: 90,
///   zones: [
///     DuetDetectionZone.rect(
///       name: 'driveway',
///       rect: const Rect.fromLTRB(0, 0.5, 1, 1),
///     ),
///   ],
/// );
/// zones.bind(tracker.bind(perCameraAnalysisStream)).listen((frame) {
///   for (final e in frame.events) {
///     if (e is DuetZoneEntered) {
///       print('track ${e.trackId} entered ${e.zone.name}');
///     }
///   }
/// });
/// ```
///
/// Membership hysteresis comes from the tracker, not from geometry: a
/// track flickering out of detection keeps its zone membership until the
/// tracker exits it, so brief model misses do not double-fire zone
/// events.
class DuetZoneMonitor {
  /// Creates a monitor over [zones].
  DuetZoneMonitor({
    required this.zones,
    this.anchor = DuetZoneAnchor.bottomCenter,
    this.rotationDegrees = 0,
    this.mirrored = false,
  }) : assert(
         zones.map((z) => z.name).toSet().length == zones.length,
         'zone names must be unique',
       ),
       assert(
         rotationDegrees % 90 == 0,
         'rotationDegrees must be a multiple of 90',
       );

  /// The monitored zones.
  final List<DuetDetectionZone> zones;

  /// Anchor used for the in-zone test.
  final DuetZoneAnchor anchor;

  /// Clockwise rotation the preview applies to the camera image. It is set
  /// again when the device turns, so this can change while the monitor runs.
  int rotationDegrees;

  /// Whether the preview is mirrored, as it usually is for a front camera.
  bool mirrored;

  /// zone name -> track ids currently inside.
  final Map<String, Set<int>> _inside = {};

  /// Advances the monitor with one tracked frame.
  DuetZoneFrame update(DuetTrackedFrame frame) {
    final events = <DuetZoneEvent>[];
    final occupancy = <String, List<DuetTrackedDetection>>{
      for (final z in zones) z.name: [],
    };
    final liveIds = {for (final t in frame.tracked) t.trackId};

    for (final zone in zones) {
      final inside = _inside.putIfAbsent(zone.name, () => <int>{});
      final nowInside = <int>{};
      for (final t in frame.tracked) {
        final upright = t.box.toUpright(
          rotationDegrees: rotationDegrees,
          mirrored: mirrored,
        );
        if (zone.containsBox(upright, anchor: anchor)) {
          nowInside.add(t.trackId);
          occupancy[zone.name]!.add(t);
          if (!inside.contains(t.trackId)) {
            events.add(DuetZoneEntered(zone: zone, detection: t));
          }
        }
      }
      // Exits: previously inside, and now either outside the zone (still
      // tracked) or gone from the frame entirely. A coasting track (in
      // the tracker's miss window) is neither -> membership holds, which
      // is the hysteresis that stops brief model misses double-firing.
      for (final id in Set<int>.from(inside)) {
        final stillTracked = liveIds.contains(id);
        final gone = frame.events.whereType<DuetObjectExited>().any(
          (e) => e.trackId == id,
        );
        if ((stillTracked && !nowInside.contains(id)) || gone) {
          inside.remove(id);
          events.add(DuetZoneExited(zone: zone, trackId: id));
        }
      }
      inside.addAll(nowInside);
    }

    return DuetZoneFrame(occupancy: occupancy, events: events);
  }

  /// Clears all memberships without emitting exit events.
  void reset() {
    _inside.clear();
  }

  /// Transforms tracked frames into zone frames.
  ///
  /// The returned stream is a broadcast stream backed by one subscription
  /// to [frames], so the monitor advances exactly once per tracked frame
  /// however many listeners it has.
  Stream<DuetZoneFrame> bind(Stream<DuetTrackedFrame> frames) =>
      sharedMappedStream(frames, update);
}
