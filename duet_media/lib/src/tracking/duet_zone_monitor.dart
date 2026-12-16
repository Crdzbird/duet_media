import 'package:duet_media/src/extensions/duet_detection_box_geometry.dart';
import 'package:duet_media/src/tracking/duet_detection_zone.dart';
import 'package:duet_media/src/tracking/duet_tracked_detection.dart';
import 'package:duet_media/src/tracking/duet_tracked_frame.dart';
import 'package:duet_media/src/tracking/duet_zone_anchor.dart';
import 'package:duet_media/src/tracking/duet_zone_event.dart';
import 'package:duet_media/src/tracking/duet_zone_frame.dart';
import 'package:duet_media/src/tracking/shared_mapped_stream.dart';
import 'package:duet_media/src/tracking/zone_members.dart';

/// Turns the frames of a `DuetDetectionTracker` into zone occupancy and
/// crossing events.
///
/// ```dart
/// final driveway = DuetDetectionZone.rect(
///   name: 'driveway',
///   rect: const Rect.fromLTRB(0, 0.5, 1, 1),
/// );
/// final monitor = DuetZoneMonitor(rotationDegrees: 90, zones: [driveway]);
/// monitor.bind(tracker.bind(oneCameraResults)).listen((frame) {
///   frame.events.whereType<DuetZoneEntered>().forEach(notify);
/// });
/// ```
///
/// A track the model misses for a moment stays in its zone until the
/// tracker exits it, so short gaps do not repeat zone events.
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

  /// Clockwise rotation the preview applies to the camera image. Set it
  /// again when the device turns.
  int rotationDegrees;

  /// Whether the preview is mirrored, as it usually is for a front camera.
  bool mirrored;

  final Map<String, ZoneMembers> _members = {};

  /// Advances the monitor with one tracked frame.
  DuetZoneFrame update(DuetTrackedFrame frame) {
    final events = <DuetZoneEvent>[];
    final occupancy = {
      for (final zone in zones) zone.name: <DuetTrackedDetection>[],
    };
    for (final zone in zones) {
      final present = frame.tracked.where((it) => _isIn(zone, it)).toList();
      final members = _members.putIfAbsent(zone.name, ZoneMembers.new);
      occupancy[zone.name]!.addAll(present);
      events.addAll(members.update(zone, present, frame));
    }
    return DuetZoneFrame(occupancy: occupancy, events: events);
  }

  bool _isIn(DuetDetectionZone zone, DuetTrackedDetection detection) =>
      zone.containsBox(
        detection.box.toUpright(
          rotationDegrees: rotationDegrees,
          mirrored: mirrored,
        ),
        anchor: anchor,
      );

  /// Clears all memberships without exit events.
  void reset() => _members.clear();

  /// Maps tracked frames to zone frames.
  ///
  /// The result is a broadcast stream with one subscription to [frames],
  /// so the monitor advances once per frame however many listeners it has.
  Stream<DuetZoneFrame> bind(Stream<DuetTrackedFrame> frames) =>
      sharedMappedStream(frames, update);
}
