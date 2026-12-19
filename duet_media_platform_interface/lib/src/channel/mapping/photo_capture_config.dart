import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes an automatic capture for the host.
extension PhotoCaptureConfigToApi on DuetPhotoCaptureConfig {
  /// This value as the host takes it.
  ApiAutoCaptureConfig toApi() => switch (this) {
    TimedPhotoCapture(:final interval) => ApiAutoCaptureConfig(
      type: ApiAutoCaptureType.timed,
      intervalMs: interval.inMilliseconds,
    ),
    FrameIntervalPhotoCapture(:final frameCount) => ApiAutoCaptureConfig(
      type: ApiAutoCaptureType.frameInterval,
      frameCount: frameCount,
    ),
  };
}
