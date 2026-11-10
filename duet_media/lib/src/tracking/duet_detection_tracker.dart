import 'dart:async';
import 'dart:ui';

import 'package:duet_media/src/tracking/shared_mapped_stream.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectedObject, DuetDetectionBox;

/// A detection with a stable identity across frames.
class DuetTrackedDetection {
  /// Creates a tracked detection.
  const DuetTrackedDetection({required this.box, required this.trackId});

  /// The underlying detection for the current frame.
  final DuetDetectionBox box;

  /// Stable id: the same physical object keeps the same id across frames
  /// while the tracker can match it (IoU + class); ids are never reused.
  final int trackId;
}

/// Lifecycle event derived from tracking.
sealed class DuetTrackEvent {
  const DuetTrackEvent();
}

/// A new object entered the frame (its track id is seen for the first
/// time).
final class DuetObjectEntered extends DuetTrackEvent {
  /// Creates an entered event.
  const DuetObjectEntered(this.detection);

  /// The newly tracked detection.
  final DuetTrackedDetection detection;
}

/// A tracked object left the frame (unmatched for more frames than the
/// tracker's miss allowance).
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

/// One tracked frame: the current detections with stable ids plus any
/// enter/exit events this frame produced.
class DuetTrackedFrame {
  /// Creates a tracked frame.
  const DuetTrackedFrame({required this.tracked, required this.events});

  /// Current-frame detections with stable [DuetTrackedDetection.trackId]s.
  final List<DuetTrackedDetection> tracked;

  /// Enter/exit events produced by this frame.
  final List<DuetTrackEvent> events;
}

class _Track {
  _Track(this.id, this.box, this.object);
  final int id;
  DuetDetectionBox box;
  final DuetDetectedObject object;
  int misses = 0;
}

/// Greedy IoU tracker (roadmap F2.1/F2.2): assigns stable ids to the
/// per-frame detection lists so overlays can animate boxes instead of
/// popping, and derives "object entered / left the frame" events so apps
/// get presence changes without polling.
///
/// Feed it ONE camera's detections (filter `analysisStream` by camera in
/// dual mode, exactly like `DuetDetectionOverlay`):
///
/// ```dart
/// final tracker = DuetDetectionTracker();
/// final tracked = tracker.bind(
///   media.analysisStream.where((r) => r.cameraId == backCameraId),
/// );
/// tracked.listen((frame) {
///   for (final e in frame.events) {
///     if (e is DuetObjectEntered) {
///       print('${e.detection.box.object.label} entered');
///     }
///   }
/// });
/// ```
///
/// Matching is greedy best-IoU within the same class: cheap (n·m for the
/// small native cap of 16 boxes), deterministic, and good enough for the
/// smooth low-count scenes on-device detection produces. A track survives
/// [maxMisses] unmatched frames before it exits — bridging one-frame model
/// flickers without keeping ghosts alive.
class DuetDetectionTracker {
  /// Creates a tracker.
  DuetDetectionTracker({
    this.iouThreshold = 0.3,
    this.maxMisses = 3,
  }) : assert(iouThreshold > 0 && iouThreshold < 1, 'iou in (0,1)'),
       assert(maxMisses >= 0, 'maxMisses >= 0');

  /// Minimum intersection-over-union for a detection to continue a track.
  final double iouThreshold;

  /// Unmatched frames a track survives before [DuetObjectExited] fires.
  final int maxMisses;

  final List<_Track> _tracks = [];
  int _nextId = 1;

  /// Intersection-over-union of two normalized boxes.
  static double iou(DuetDetectionBox a, DuetDetectionBox b) {
    final ra = Rect.fromLTRB(a.xmin, a.ymin, a.xmax, a.ymax);
    final rb = Rect.fromLTRB(b.xmin, b.ymin, b.xmax, b.ymax);
    final inter = ra.intersect(rb);
    if (inter.width <= 0 || inter.height <= 0) return 0;
    final interArea = inter.width * inter.height;
    final unionArea = ra.width * ra.height + rb.width * rb.height - interArea;
    return unionArea <= 0 ? 0 : interArea / unionArea;
  }

  /// Advances the tracker with one frame's detections and returns the
  /// tracked frame. Passing detections from alternating cameras corrupts
  /// identity — use one tracker per camera.
  DuetTrackedFrame update(List<DuetDetectionBox> detections) {
    final events = <DuetTrackEvent>[];
    final tracked = <DuetTrackedDetection>[];
    final unmatched = List<DuetDetectionBox>.from(detections);
    final matchedTracks = <_Track>{};

    // Greedy: repeatedly take the globally best (track, detection) IoU
    // pair above threshold, same class only.
    while (true) {
      _Track? bestTrack;
      DuetDetectionBox? bestDet;
      var bestIou = iouThreshold;
      for (final t in _tracks) {
        if (matchedTracks.contains(t)) continue;
        for (final d in unmatched) {
          if (d.object != t.object) continue;
          final v = iou(t.box, d);
          if (v >= bestIou) {
            bestIou = v;
            bestTrack = t;
            bestDet = d;
          }
        }
      }
      if (bestTrack == null || bestDet == null) break;
      bestTrack
        ..box = bestDet
        ..misses = 0;
      matchedTracks.add(bestTrack);
      unmatched.remove(bestDet);
      tracked.add(
        DuetTrackedDetection(box: bestDet, trackId: bestTrack.id),
      );
    }

    // Remaining detections start new tracks (enter events).
    for (final d in unmatched) {
      final track = _Track(_nextId++, d, d.object);
      _tracks.add(track);
      final td = DuetTrackedDetection(box: d, trackId: track.id);
      tracked.add(td);
      events.add(DuetObjectEntered(td));
    }

    // Unmatched tracks age; past maxMisses they exit.
    for (final t in List<_Track>.from(_tracks)) {
      if (matchedTracks.contains(t) || t.misses < 0) continue;
      if (unmatched.any((d) => identical(d, t.box))) continue;
      if (!tracked.any((td) => td.trackId == t.id)) {
        t.misses += 1;
        if (t.misses > maxMisses) {
          _tracks.remove(t);
          events.add(
            DuetObjectExited(
              trackId: t.id,
              object: t.object,
              lastBox: t.box,
            ),
          );
        }
      }
    }

    return DuetTrackedFrame(tracked: tracked, events: events);
  }

  /// Number of live tracks (including ones coasting through misses).
  int get activeTrackCount => _tracks.length;

  /// Drops all tracks without emitting exit events (e.g. on camera
  /// switch, where identity is meaningless across lenses).
  void reset() {
    _tracks.clear();
  }

  /// Transforms an analysis stream into tracked frames. Results without
  /// detections (detector inactive) are skipped; empty detection lists
  /// still advance aging so exits fire.
  ///
  /// The returned stream is a broadcast stream backed by one subscription
  /// to [results], so any number of listeners see the same frames and the
  /// tracker advances exactly once per analysis result.
  Stream<DuetTrackedFrame> bind(Stream<DuetAnalysisResult> results) =>
      sharedMappedStream(
        results,
        (result) => switch (result.detections) {
          null => null,
          final detections => update(detections),
        },
      );
}
