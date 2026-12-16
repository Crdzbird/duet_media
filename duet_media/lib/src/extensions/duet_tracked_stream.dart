import 'package:duet_media/src/tracking/duet_detection_tracker.dart';
import 'package:duet_media/src/tracking/duet_detection_zones.dart';

/// Adapters for the tracked frames a `DuetDetectionTracker` produces.
///
/// ```dart
/// final tracked = media.analysisStream.forCamera(id).tracked();
/// tracked.entered.listen((e) => print('${e.detection.box.object.label}'));
/// tracked.inZones([driveway]).listen((frame) => print(frame.occupancy));
/// ```
extension DuetTrackedStream on Stream<DuetTrackedFrame> {
  /// One event per object that entered the frame.
  Stream<DuetObjectEntered> get entered =>
      expand((frame) => frame.events.whereType<DuetObjectEntered>());

  /// One event per object that left the frame.
  Stream<DuetObjectExited> get exited =>
      expand((frame) => frame.events.whereType<DuetObjectExited>());

  /// Zone occupancy and crossing events; see [DuetZoneMonitor.bind].
  ///
  /// Zones are drawn on the upright preview, so pass the rotation and mirroring
  /// the preview uses. Keep a [DuetZoneMonitor] instead when the device can
  /// turn while the stream runs.
  Stream<DuetZoneFrame> inZones(
    List<DuetDetectionZone> zones, {
    DuetZoneAnchor anchor = DuetZoneAnchor.bottomCenter,
    int rotationDegrees = 0,
    bool mirrored = false,
  }) => DuetZoneMonitor(
    zones: zones,
    anchor: anchor,
    rotationDegrees: rotationDegrees,
    mirrored: mirrored,
  ).bind(this);
}
