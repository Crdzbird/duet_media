part of 'duet_zone_event.dart';

/// A tracked object's anchor moved into [zone].
final class DuetZoneEntered extends DuetZoneEvent {
  /// Creates a zone-entered event.
  const DuetZoneEntered({
    required DuetDetectionZone zone,
    required this.detection,
  }) : super._(zone, 0);

  /// The detection that entered.
  final DuetTrackedDetection detection;

  @override
  int get trackId => detection.trackId;
}
