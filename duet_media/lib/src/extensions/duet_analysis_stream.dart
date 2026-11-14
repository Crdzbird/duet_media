import 'package:duet_media/src/extensions/latest_every.dart' as throttle;
import 'package:duet_media/src/tracking/duet_detection_tracker.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectedObject;

/// Filters and adapters for `DuetMedia.analysisStream`.
///
/// ```dart
/// media.analysisStream
///     .forCamera(backCameraId)
///     .whereObject(DuetDetectedObject.person)
///     .listen((result) => print(result.objectScore));
/// ```
extension DuetAnalysisStream on Stream<DuetAnalysisResult> {
  /// Only results from the camera with [cameraId].
  Stream<DuetAnalysisResult> forCamera(String cameraId) =>
      where((result) => result.cameraId == cameraId);

  /// Only results where the model matched something.
  Stream<DuetAnalysisResult> get withDetections =>
      where((result) => result.objectDetected);

  /// Only results whose winning detection is [object].
  Stream<DuetAnalysisResult> whereObject(DuetDetectedObject object) =>
      where((result) => result.objectDetected && result.objectType == object);

  /// Only results where motion was detected.
  Stream<DuetAnalysisResult> get withMotion =>
      where((result) => result.motionDetected);

  /// At most one result per [interval], always the newest. Use it for UI
  /// that shows a recent value rather than every analyzed frame.
  Stream<DuetAnalysisResult> latestEvery(Duration interval) =>
      throttle.latestEvery(this, interval);

  /// Tracked frames with stable ids; see [DuetDetectionTracker.bind]. Pass
  /// ONE camera's results (`forCamera` first in dual mode). A [tracker]
  /// can be supplied to keep its state or tune its thresholds.
  Stream<DuetTrackedFrame> tracked({DuetDetectionTracker? tracker}) =>
      (tracker ?? DuetDetectionTracker()).bind(this);
}
