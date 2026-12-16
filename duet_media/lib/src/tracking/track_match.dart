import 'package:duet_media/src/tracking/box_overlap.dart';
import 'package:duet_media/src/tracking/object_track.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;

/// A track paired with the detection that continues it.
final class TrackMatch {
  /// Pairs [track] with [box].
  const factory TrackMatch({
    required ObjectTrack track,
    required DuetDetectionBox box,
  }) = TrackMatch._;

  const TrackMatch._({required this.track, required this.box});

  /// The track being continued.
  final ObjectTrack track;

  /// The detection that continues it.
  final DuetDetectionBox box;

  /// The pair of the same category that overlaps most, or null when no
  /// pair overlaps by at least [minOverlap].
  static TrackMatch? best(
    List<ObjectTrack> tracks,
    List<DuetDetectionBox> boxes, {
    required double minOverlap,
  }) {
    TrackMatch? best;
    var bestOverlap = minOverlap;
    for (final track in tracks) {
      for (final box in boxes) {
        if (box.object != track.object) continue;
        final overlap = boxOverlap(track.box, box);
        if (overlap >= bestOverlap) {
          bestOverlap = overlap;
          best = TrackMatch(track: track, box: box);
        }
      }
    }
    return best;
  }
}
