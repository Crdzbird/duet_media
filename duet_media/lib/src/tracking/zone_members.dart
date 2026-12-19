import 'package:duet_media/src/tracking/duet_detection_zone.dart';
import 'package:duet_media/src/tracking/duet_track_event.dart';
import 'package:duet_media/src/tracking/duet_tracked_detection.dart';
import 'package:duet_media/src/tracking/duet_tracked_frame.dart';
import 'package:duet_media/src/tracking/duet_zone_event.dart';

/// The track ids currently inside one zone.
final class ZoneMembers {
  /// Creates an empty zone.
  factory ZoneMembers() = ZoneMembers._;

  ZoneMembers._();

  final Set<int> _ids = {};

  /// Moves on to [frame], in which [present] are the detections inside
  /// [zone], and returns the crossings: first entries, then exits.
  ///
  /// A member that [frame] neither tracks nor reports as exited is only
  /// missed by the model for a moment, so it stays a member.
  List<DuetZoneEvent> update(
    DuetDetectionZone zone,
    List<DuetTrackedDetection> present,
    DuetTrackedFrame frame,
  ) {
    final presentIds = {for (final it in present) it.trackId};
    final movedOut = {
      for (final it in frame.tracked) it.trackId,
    }.difference(presentIds);
    final gone = {
      for (final event in frame.events.whereType<DuetObjectExited>())
        event.trackId,
    };
    final entered = [
      for (final it in present)
        if (!_ids.contains(it.trackId))
          DuetZoneEntered(zone: zone, detection: it),
    ];
    final left = _ids.intersection(movedOut.union(gone));
    _ids
      ..removeAll(left)
      ..addAll(presentIds);
    return [
      ...entered,
      for (final id in left) DuetZoneExited(zone: zone, trackId: id),
    ];
  }
}
