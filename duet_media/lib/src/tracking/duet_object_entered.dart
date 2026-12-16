part of 'duet_track_event.dart';

/// A new object entered the frame: its track id is seen for the first
/// time.
final class DuetObjectEntered extends DuetTrackEvent {
  /// Creates an entered event.
  const DuetObjectEntered(this.detection);

  /// The newly tracked detection.
  final DuetTrackedDetection detection;
}
