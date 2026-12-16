part of 'duet_zone_event.dart';

/// A tracked object left [zone], by moving out of it or by leaving the
/// frame.
final class DuetZoneExited extends DuetZoneEvent {
  /// Creates a zone-exited event.
  const DuetZoneExited({required DuetDetectionZone zone, required int trackId})
    : super._(zone, trackId);
}
