import 'package:duet_media_platform_interface/src/models/duet_detection_camera.dart';
import 'package:duet_media_platform_interface/src/models/duet_live_frame_settings.dart';
import 'package:duet_media_platform_interface/src/models/duet_stream_config.dart';

/// Copy support for [DuetStreamConfig].
extension DuetStreamConfigCopy on DuetStreamConfig {
  /// Copies with the given fields replaced.
  ///
  /// [duration], [camera] and [live] are nullable on the config, so they take a
  /// getter: pass `duration: () => null` to clear it, and omit it to keep the
  /// current value.
  DuetStreamConfig copyWith({
    int? fps,
    int? jpegQuality,
    int? maxWidth,
    Duration? Function()? duration,
    DuetDetectionCamera? Function()? camera,
    DuetLiveFrameSettings? Function()? live,
  }) => DuetStreamConfig(
    fps: fps ?? this.fps,
    jpegQuality: jpegQuality ?? this.jpegQuality,
    maxWidth: maxWidth ?? this.maxWidth,
    duration: duration == null ? this.duration : duration(),
    camera: camera == null ? this.camera : camera(),
    live: live == null ? this.live : live(),
  );
}
