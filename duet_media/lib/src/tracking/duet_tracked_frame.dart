import 'package:duet_media/src/tracking/duet_track_event.dart';
import 'package:duet_media/src/tracking/duet_tracked_detection.dart';

/// One tracked frame: the current detections with stable ids, plus the
/// enter and exit events this frame produced.
class DuetTrackedFrame {
  /// Creates a tracked frame.
  const DuetTrackedFrame({required this.tracked, required this.events});

  /// Current detections with stable [DuetTrackedDetection.trackId]s.
  final List<DuetTrackedDetection> tracked;

  /// Enter and exit events produced by this frame.
  final List<DuetTrackEvent> events;
}
