part of 'duet_track_event.dart';

/// A tracked object left the frame: it stayed unmatched for more frames
/// than the tracker allows.
final class DuetObjectExited extends DuetTrackEvent {
  /// Creates an exited event.
  const DuetObjectExited({
    required this.trackId,
    required this.object,
    required this.lastBox,
  });

  /// The id that disappeared.
  final int trackId;

  /// Category of the departed object.
  final DuetDetectedObject object;

  /// Where it was last seen.
  final DuetDetectionBox lastBox;
}
