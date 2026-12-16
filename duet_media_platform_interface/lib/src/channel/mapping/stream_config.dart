import 'package:duet_media_platform_interface/src/channel/mapping/live_frame_settings.dart';
import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes a stream configuration for the host.
extension StreamConfigToApi on DuetStreamConfig {
  /// This value as the host takes it.
  ApiStreamConfig toApi() => ApiStreamConfig(
    fps: fps,
    jpegQuality: jpegQuality,
    maxWidth: maxWidth,
    durationMs: duration?.inMilliseconds,
    camera: camera == null
        ? null
        : ApiDetectionCamera.values.byName(camera!.name),
    live: live?.toApi(),
  );
}
