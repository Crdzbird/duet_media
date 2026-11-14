import 'package:duet_media_platform_interface/src/models/duet_detection_camera.dart';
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
    this.camera = DuetDetectionCamera.back,
  }) : assert(fps > 0, 'fps must be positive'),
       assert(
         jpegQuality >= 1 && jpegQuality <= 100,
         'jpegQuality must be 1 to 100',
       ),
       assert(maxWidth > 0, 'maxWidth must be positive');

  /// Target frames per second. Actual rate is capped by the camera's
  /// analysis frame rate.
  final int fps;

  /// JPEG compression quality, 1–100.
  final int jpegQuality;

  /// Longest-side cap in pixels; frames are downscaled to fit.
  final int maxWidth;

  /// How long to stream after the last trigger.
  ///
  /// Null (the default) means: MANUAL streams (`startStreaming`) run until
  /// `stopStreaming` is called; DETECTION-triggered streams fall back to
  /// the native default window of 10 seconds after the last detection.
  /// When set, each new detection extends the window by this much.
  final Duration? duration;

  /// For MANUAL streaming: which camera(s) to stream. In dual mode
  /// [DuetDetectionCamera.both] streams both cameras concurrently —
  /// tell frames apart via `DuetStreamFrame.cameraId`. Ignored for
  /// detection-triggered streams, which follow the detecting camera.
  final DuetDetectionCamera camera;

  @override
  List<Object?> get props => [fps, jpegQuality, maxWidth, duration, camera];
}
