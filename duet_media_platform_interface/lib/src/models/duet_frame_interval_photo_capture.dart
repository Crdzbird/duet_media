part of 'duet_photo_capture_config.dart';

/// Capture a photo every [frameCount] frames.
final class FrameIntervalPhotoCapture extends DuetPhotoCaptureConfig {
  /// Creates a [FrameIntervalPhotoCapture].
  const FrameIntervalPhotoCapture({required this.frameCount});

  /// Number of frames between consecutive captures.
  final int frameCount;

  @override
  List<Object?> get props => [frameCount];
}
