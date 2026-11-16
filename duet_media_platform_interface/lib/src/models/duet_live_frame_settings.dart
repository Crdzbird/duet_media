import 'package:duet_media_platform_interface/src/models/duet_live_aspect_ratio.dart';
import 'package:duet_media_platform_interface/src/models/duet_live_frame_size.dart';
import 'package:equatable/equatable.dart';

/// Size, aspect ratio and JPEG quality of the live frame stream.
///
/// Set it on `DuetStreamConfig.live`. Each platform picks the camera
/// output closest to the request, crops it to [aspectRatio] around the
/// centre and scales it down to [size]. It never scales up. Every
/// `DuetStreamFrame` reports the size it actually has, so callers read
/// `width` and `height` rather than assume the request was met.
///
/// The live stream is separate from frame analysis: detection keeps its
/// own small analysis size whatever is set here.
final class DuetLiveFrameSettings extends Equatable {
  /// Creates live frame settings. [aspectRatio] defaults to
  /// [DuetLiveAspectRatio.sensor] and [jpegQuality] to 70.
  const factory DuetLiveFrameSettings({
    required DuetLiveFrameSize size,
    DuetLiveAspectRatio aspectRatio,
    int jpegQuality,
  }) = DuetLiveFrameSettings._;

  const DuetLiveFrameSettings._({
    required this.size,
    this.aspectRatio = DuetLiveAspectRatio.sensor,
    this.jpegQuality = 70,
  }) : assert(
         jpegQuality >= 1 && jpegQuality <= 100,
         'jpegQuality must be 1 to 100',
       );

  /// The size bound.
  final DuetLiveFrameSize size;

  /// The aspect ratio the camera output is cropped to.
  final DuetLiveAspectRatio aspectRatio;

  /// JPEG compression quality, 1 to 100.
  final int jpegQuality;

  @override
  List<Object?> get props => [size, aspectRatio, jpegQuality];
}
