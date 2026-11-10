import 'package:duet_media/duet_media.dart';

/// A person box in the upper-left quadrant.
const personBox = DuetDetectionBox(
  object: DuetDetectedObject.person,
  score: 0.9,
  ymin: 0.1,
  xmin: 0.1,
  ymax: 0.5,
  xmax: 0.5,
);

/// An analysis result carrying [boxes], attributed to [cameraId].
DuetAnalysisResult detectionResult(
  List<DuetDetectionBox> boxes, {
  String? cameraId,
}) => DuetAnalysisResult(
  motionDetected: true,
  changePercentage: 0.1,
  humanDetected: false,
  humanConfidence: 0,
  cameraId: cameraId,
  detections: boxes,
);
