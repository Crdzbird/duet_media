import 'package:duet_media/src/tracking/duet_tracked_detection.dart';
import 'package:duet_media/src/tracking/duet_zone_event.dart';

/// Which tracked detections are in each zone after one frame, plus the
/// crossing events that frame produced.
class DuetZoneFrame {
  /// Creates a zone frame.
  const DuetZoneFrame({required this.occupancy, required this.events});

  /// The detections currently inside each zone, by zone name.
  final Map<String, List<DuetTrackedDetection>> occupancy;

  /// Zone enter and exit events produced by this frame.
  final List<DuetZoneEvent> events;
}
