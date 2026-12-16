import 'package:duet_media/src/tracking/duet_track_event.dart';
import 'package:duet_media/src/tracking/object_track.dart';
import 'package:duet_media/src/tracking/track_match.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;

/// The objects a tracker currently follows.
final class ObjectTracks {
  /// Creates an empty set of tracks.
  factory ObjectTracks() = ObjectTracks._;

  ObjectTracks._();

  final List<ObjectTrack> _tracks = [];
  int _nextId = 1;

  /// Number of live tracks.
  int get length => _tracks.length;

  /// Drops every track. Ids are not used again.
  void clear() => _tracks.clear();

  /// Continues tracks with the boxes in [unmatched], best overlap first.
  /// Returns the continued tracks and takes their boxes out of [unmatched].
  List<ObjectTrack> continueWith(
    List<DuetDetectionBox> unmatched, {
    required double minOverlap,
  }) {
    final open = List.of(_tracks);
    final continued = <ObjectTrack>[];
    while (true) {
      final match = TrackMatch.best(open, unmatched, minOverlap: minOverlap);
      if (match == null) return continued;
      match.track.continueWith(match.box);
      open.remove(match.track);
      unmatched.remove(match.box);
      continued.add(match.track);
    }
  }

  /// Starts a new track at [box].
  DuetObjectEntered start(DuetDetectionBox box) {
    final track = ObjectTrack(id: _nextId++, box: box);
    _tracks.add(track);
    return DuetObjectEntered(track.detection);
  }

  /// Counts a miss for every track that was neither [continued] nor started
  /// from a box in [started], and drops those with more than [maxMisses].
  List<DuetObjectExited> age({
    required List<ObjectTrack> continued,
    required List<DuetDetectionBox> started,
    required int maxMisses,
  }) {
    final exited = <DuetObjectExited>[];
    for (final track in List.of(_tracks)) {
      if (continued.contains(track)) continue;
      if (started.any((box) => identical(box, track.box))) continue;
      track.misses += 1;
      if (track.misses <= maxMisses) continue;
      _tracks.remove(track);
      exited.add(
        DuetObjectExited(
          trackId: track.id,
          object: track.object,
          lastBox: track.box,
        ),
      );
    }
    return exited;
  }
}
