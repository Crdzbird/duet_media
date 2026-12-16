import 'dart:async';

import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectionBox;

/// The detections an overlay shows: those of one camera, from a stream
/// that can be replaced.
final class DetectionFeed {
  /// Creates a feed that calls [onDetections] for each result of the
  /// camera that [cameraId] names at that moment, or of any camera when it
  /// returns null.
  factory DetectionFeed({
    required String? Function() cameraId,
    required void Function(List<DuetDetectionBox> boxes) onDetections,
  }) = DetectionFeed._;

  DetectionFeed._({required this._cameraId, required this._onDetections});

  final String? Function() _cameraId;
  final void Function(List<DuetDetectionBox> boxes) _onDetections;
  StreamSubscription<DuetAnalysisResult>? _subscription;

  /// Follows [results] from now on. It is subscribed to before the old
  /// stream is cancelled, so a shared upstream never sees its listener
  /// count drop to zero.
  void follow(Stream<DuetAnalysisResult> results) {
    final previous = _subscription;
    _subscription = results.listen(_onResult);
    unawaited(previous?.cancel());
  }

  /// Stops listening.
  void cancel() => unawaited(_subscription?.cancel());

  /// A result without a detection list means the detector is inactive, so
  /// it is skipped and the overlay keeps what it shows.
  void _onResult(DuetAnalysisResult result) {
    final cameraId = _cameraId();
    if (cameraId != null && result.cameraId != cameraId) return;
    final boxes = result.detections;
    if (boxes != null) _onDetections(boxes);
  }
}
