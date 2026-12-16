import 'package:duet_media/src/tracking/box_overlap.dart';
import 'package:duet_media/src/tracking/duet_track_event.dart';
import 'package:duet_media/src/tracking/duet_tracked_frame.dart';
import 'package:duet_media/src/tracking/object_tracks.dart';
import 'package:duet_media/src/tracking/shared_mapped_stream.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectionBox;

export 'duet_track_event.dart';
export 'duet_tracked_detection.dart';
export 'duet_tracked_frame.dart';

/// Gives detections stable ids across frames, so overlays can animate
/// boxes and apps learn when an object enters or leaves the frame.
///
/// Use one tracker per camera:
///
/// ```dart
/// final tracked = DuetDetectionTracker().bind(
///   media.analysisStream.where((r) => r.cameraId == backCameraId),
/// );
/// ```
///
/// Each frame, the track and detection of the same class that overlap
/// most are paired first. A track survives [maxMisses] unmatched frames,
/// which hides short gaps in the model's output.
class DuetDetectionTracker {
  /// Creates a tracker.
  DuetDetectionTracker({this.iouThreshold = 0.3, this.maxMisses = 3})
    : assert(iouThreshold > 0 && iouThreshold < 1, 'iou in (0,1)'),
      assert(maxMisses >= 0, 'maxMisses >= 0');

  /// Minimum intersection over union for a detection to continue a track.
  final double iouThreshold;

  /// Unmatched frames a track survives before [DuetObjectExited] fires.
  final int maxMisses;

  final ObjectTracks _tracks = ObjectTracks();

  /// Intersection over union of two normalized boxes.
  static double iou(DuetDetectionBox a, DuetDetectionBox b) => boxOverlap(a, b);

  /// Number of live tracks, including ones in their miss allowance.
  int get activeTrackCount => _tracks.length;

  /// Advances the tracker by one frame of one camera's [detections].
  DuetTrackedFrame update(List<DuetDetectionBox> detections) {
    final unmatched = List.of(detections);
    final continued = _tracks.continueWith(unmatched, minOverlap: iouThreshold);
    final entered = unmatched.map(_tracks.start).toList();
    final exited = _tracks.age(
      continued: continued,
      started: unmatched,
      maxMisses: maxMisses,
    );
    return DuetTrackedFrame(
      tracked: [
        for (final track in continued) track.detection,
        for (final event in entered) event.detection,
      ],
      events: [...entered, ...exited],
    );
  }

  /// Drops all tracks without exit events, for example on a camera switch.
  void reset() => _tracks.clear();

  /// Maps analysis results to tracked frames. Results without a detection
  /// list are skipped; empty lists still age the tracks.
  ///
  /// The result is a broadcast stream with one subscription to [results],
  /// so the tracker advances once per result however many listeners it has.
  Stream<DuetTrackedFrame> bind(Stream<DuetAnalysisResult> results) =>
      sharedMappedStream(
        results,
        (result) => switch (result.detections) {
          null => null,
          final detections => update(detections),
        },
      );
}
