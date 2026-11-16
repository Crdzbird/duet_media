import 'package:duet_media_platform_interface/src/models/duet_live_aspect_ratio.dart';
import 'package:duet_media_platform_interface/src/models/duet_live_frame_settings.dart';
import 'package:duet_media_platform_interface/src/models/duet_live_frame_size.dart';

/// Copy support for [DuetLiveFrameSettings].
extension DuetLiveFrameSettingsCopy on DuetLiveFrameSettings {
  /// Copies with the given fields replaced.
  DuetLiveFrameSettings copyWith({
    DuetLiveFrameSize? size,
    DuetLiveAspectRatio? aspectRatio,
    int? jpegQuality,
  }) => DuetLiveFrameSettings(
    size: size ?? this.size,
    aspectRatio: aspectRatio ?? this.aspectRatio,
    jpegQuality: jpegQuality ?? this.jpegQuality,
  );
}
