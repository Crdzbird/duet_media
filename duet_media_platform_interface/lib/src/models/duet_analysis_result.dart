import 'package:duet_media_platform_interface/src/models/duet_detected_object.dart';
import 'package:duet_media_platform_interface/src/models/duet_detection_box.dart';
import 'package:duet_media_platform_interface/src/models/duet_lens_direction.dart';
import 'package:equatable/equatable.dart';

/// Result of native-side frame analysis (motion + human detection).
///
/// Delivered via `DuetMediaPlatform.analysisStream` without any pixel
/// data crossing the platform channel.
final class DuetAnalysisResult extends Equatable {
  /// Creates a [DuetAnalysisResult].
  const DuetAnalysisResult({
    required this.motionDetected,
    required this.changePercentage,
    required this.humanDetected,
    required this.humanConfidence,
    this.objectDetected = false,
    this.objectType = DuetDetectedObject.unknown,
    this.objectScore = 0,
    this.lensDirection,
    this.cameraId,
    this.luminance,
    this.isLowLight = false,
    this.detections,
  });

  /// Whether motion was detected in the frame.
  final bool motionDetected;

  /// Fraction of the analysis grid that changed (0.0 to 1.0); see
  /// `DuetFrameAnalysisConfig.motionThreshold`.
  final double changePercentage;

  /// Whether a human shape was detected (heuristic).
  final bool humanDetected;

  /// Confidence of human detection (0.0–1.0).
  final double humanConfidence;

  /// Whether the TFLite object detector found an object above threshold.
  final bool objectDetected;

  /// Category of the top detected object ([DuetDetectedObject.unknown]
  /// when nothing was detected or the class id is outside the taxonomy).
  final DuetDetectedObject objectType;

  /// Score of the top detected object (0.0–1.0).
  final double objectScore;

  /// Lens of the camera stream this result came from. Distinguishes
  /// streams when `DuetDetectionCamera.both` is configured.
  final DuetLensDirection? lensDirection;

  /// Platform id of the source camera.
  final String? cameraId;

  /// Average frame luminance, 0.0 (black) – 1.0 (white), or null when the
  /// platform did not report it.
  final double? luminance;

  /// Whether the frame is darker than the configured low-light threshold.
  /// Detection models are unreliable in the dark — callers can surface a
  /// warning or adapt behavior.
  final bool isLowLight;

  /// All detections above threshold from the analyzed frame, sorted by
  /// descending score (capped natively, currently at 16). Null when the
  /// TFLite detector is not active for this stream. Box coordinates are
  /// normalized to the analyzed frame in sensor orientation — paint them
  /// in texture space (e.g. `DuetCameraPreview.overlay`) and the preview's
  /// rotation/mirror transform aligns them for free.
  final List<DuetDetectionBox>? detections;

  /// Human-readable label of the top detected object, or null when
  /// nothing was detected.
  String? get objectLabel => objectDetected ? objectType.label : null;

  @override
  List<Object?> get props => [
    motionDetected,
    changePercentage,
    humanDetected,
    humanConfidence,
    objectDetected,
    objectType,
    objectScore,
    lensDirection,
    cameraId,
    luminance,
    isLowLight,
    detections,
  ];
}
