import 'package:duet_media_platform_interface/src/models/duet_detection_camera.dart';
import 'package:duet_media_platform_interface/src/models/duet_stream_config.dart';

/// Copy support for [DuetStreamConfig].
extension DuetStreamConfigCopy on DuetStreamConfig {
  /// Copies with the given fields replaced.
  ///
  /// [duration] is nullable on the config, so it takes a getter: pass
  /// `duration: () => null` to clear it, and omit it to keep the current
  /// value.
  DuetStreamConfig copyWith({
    int? fps,
    int? jpegQuality,
    int? maxWidth,
    Duration? Function()? duration,
    DuetDetectionCamera? camera,
  }) => DuetStreamConfig(
    fps: fps ?? this.fps,
    jpegQuality: jpegQuality ?? this.jpegQuality,
    maxWidth: maxWidth ?? this.maxWidth,
    duration: duration == null ? this.duration : duration(),
    camera: camera ?? this.camera,
  );
}
