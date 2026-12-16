import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes the actions of a detection for the host.
extension DetectionActionsToApi on DuetDetectionActions {
  /// This value as the host takes it.
  ApiDetectionActionConfig toApi() => ApiDetectionActionConfig(
    takePhoto: takePhoto,
    startRecording: startRecording,
    startStreaming: startStreaming,
    photoOutputDirectory: photoOutputDirectory,
    videoOutputDirectory: videoOutputDirectory,
    recordingDurationMs: recordingDuration?.inMilliseconds,
    photoJpegQuality: photoJpegQuality,
    photoIntervalMs: photoInterval?.inMilliseconds,
    maxRecordingDurationMs: maxRecordingDuration?.inMilliseconds,
    videoBitrate: videoBitrate,
  );
}
