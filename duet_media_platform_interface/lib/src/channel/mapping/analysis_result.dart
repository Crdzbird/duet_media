import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Reads the result of one analyzed frame.
extension AnalysisResultToModel on ApiAnalysisResult {
  /// This value as a model.
  DuetAnalysisResult toModel() => DuetAnalysisResult(
    motionDetected: motionDetected,
    changePercentage: changePercentage,
    humanDetected: humanDetected,
    humanConfidence: humanConfidence,
    objectDetected: objectDetected,
    objectType: DuetDetectedObject.fromClassId(objectClassId),
    objectScore: objectScore,
    lensDirection: lensDirection != null
        ? DuetLensDirection.values.byName(lensDirection!.name)
        : null,
    cameraId: cameraId,
    luminance: luminance,
    isLowLight: lowLight ?? false,
    detections: detections
        ?.map(
          (d) => DuetDetectionBox(
            object: DuetDetectedObject.fromClassId(d.classId),
            score: d.score,
            ymin: d.ymin,
            xmin: d.xmin,
            ymax: d.ymax,
            xmax: d.xmax,
          ),
        )
        .toList(),
  );
}
