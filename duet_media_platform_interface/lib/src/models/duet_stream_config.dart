import 'package:duet_media_platform_interface/src/models/duet_detection_camera.dart';
import 'package:duet_media_platform_interface/src/models/duet_live_frame_settings.dart';
import 'package:equatable/equatable.dart';

/// Configuration for JPEG frame streaming, used both for manual
/// streaming (`startStreaming`) and detection-triggered streaming
/// (`DuetDetectionActions.startStreaming`).
final class DuetStreamConfig extends Equatable {
  /// Creates a [DuetStreamConfig].
  const DuetStreamConfig({
    this.fps = 5,
    this.jpegQuality = 70,
    this.maxWidth = 640,
    this.duration,
    this.camera,
    this.live,
  }) : assert(fps > 0, 'fps must be positive'),
       assert(
         jpegQuality >= 1 && jpegQuality <= 100,
         'jpegQuality must be 1 to 100',
       ),
       assert(maxWidth > 0, 'maxWidth must be positive');

  /// Target frames per second. Actual rate is capped by the camera's
  /// analysis frame rate.
  final int fps;

  /// JPEG compression quality, 1 to 100. Replaced by
  /// [DuetLiveFrameSettings.jpegQuality] when [live] is set.
  final int jpegQuality;

  /// Longest-side cap in pixels; frames are downscaled to fit. Ignored
  /// when [live] is set.
  final int maxWidth;

  /// How long to stream after the last trigger.
  ///
  /// Null (the default) means: MANUAL streams (`startStreaming`) run until
  /// `stopStreaming` is called; DETECTION-triggered streams fall back to
  /// the native default window of 10 seconds after the last detection.
  /// When set, each new detection extends the window by this much.
  final Duration? duration;

  /// Cameras that manual streaming streams.
  ///
  /// Null, the default, is the active camera of a single camera session,
  /// whichever way it faces, and the back camera in dual mode.
  /// In dual mode [DuetDetectionCamera.both] streams both at once; tell the
  /// frames apart with `DuetStreamFrame.cameraId`. Streams started by a
  /// detection ignore this and follow the camera that detected.
  final DuetDetectionCamera? camera;

  /// Size, aspect ratio and quality of the live frames.
  ///
  /// Null (the default) keeps the behaviour from before this setting
  /// existed: frames come from the frame-analysis path, capped by
  /// [maxWidth], which is 320x240 on Android. Set it to stream a bigger
  /// or differently shaped picture without changing what detection
  /// analyzes.
  ///
  /// Calling `startStreaming` again with a different value changes a
  /// running stream. On Android a value that needs a different camera
  /// output size reconfigures the capture session once (a short preview
  /// stall, and a short gap in a recording that is running). iOS and macOS
  /// apply it to the next frame without touching the session.
  final DuetLiveFrameSettings? live;

  @override
  List<Object?> get props => [
    fps,
    jpegQuality,
    maxWidth,
    duration,
    camera,
    live,
  ];
}
