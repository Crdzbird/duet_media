import 'package:duet_media/src/tracking/duet_detection_zone.dart';
import 'package:duet_media/src/tracking/duet_tracked_detection.dart';

part 'duet_zone_entered.dart';
part 'duet_zone_exited.dart';

/// Zone-crossing event.
sealed class DuetZoneEvent {
  const DuetZoneEvent._(this.zone, this.trackId);

  /// The zone crossed.
  final DuetDetectionZone zone;

  /// Stable id of the crossing track (from `DuetDetectionTracker`).
  final int trackId;
}
