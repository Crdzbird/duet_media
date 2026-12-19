import 'package:duet_media/src/tracking/duet_tracked_detection.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectedObject, DuetDetectionBox;

/// One object a tracker follows from frame to frame.
final class ObjectTrack {
  /// Starts a track at [box].
  factory ObjectTrack({required int id, required DuetDetectionBox box}) =
      ObjectTrack._;

  ObjectTrack._({required this.id, required this.box});

  /// The id given to the object for its whole life.
  final int id;

  /// Where the object was last seen.
  DuetDetectionBox box;

  /// Frames in a row without a matching detection.
  int misses = 0;

  /// The object's category. Only boxes of the same category continue a
  /// track, so it never changes.
  DuetDetectedObject get object => box.object;

  /// The last sighting, as reported to the app.
  DuetTrackedDetection get detection =>
      DuetTrackedDetection(box: box, trackId: id);

  /// Moves the track to [next], the detection that continues it.
  void continueWith(DuetDetectionBox next) {
    box = next;
    misses = 0;
  }
}
