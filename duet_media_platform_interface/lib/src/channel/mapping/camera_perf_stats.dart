import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Reads the measurements of an analyzed camera.
extension CameraPerfStatsToModel on ApiCameraPerfStats {
  /// This value as a model.
  DuetCameraPerfStats toModel() => DuetCameraPerfStats(
    cameraId: cameraId,
    analyzedFrames: analyzedFrames,
    droppedFrames: droppedFrames,
    analyzedFps: analyzedFps,
    stagingCopyUs: stagingCopyUs,
    nativeAnalysisUs: nativeAnalysisUs,
    activeDelegate: activeDelegate,
    effectiveSkipFrames: effectiveSkipFrames,
  );
}
