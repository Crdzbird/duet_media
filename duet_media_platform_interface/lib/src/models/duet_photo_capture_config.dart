import 'package:equatable/equatable.dart';

/// Configuration for automatic photo capture during recording.
sealed class DuetPhotoCaptureConfig extends Equatable {
  const DuetPhotoCaptureConfig();

  @override
  List<Object?> get props => const [];
}

/// Capture a photo at a fixed time interval.
final class TimedPhotoCapture extends DuetPhotoCaptureConfig {
  /// Creates a [TimedPhotoCapture].
  const TimedPhotoCapture({required this.interval});

  /// Duration between consecutive photo captures.
  final Duration interval;

  @override
  List<Object?> get props => [interval];
}

/// Capture a photo every [frameCount] frames.
final class FrameIntervalPhotoCapture extends DuetPhotoCaptureConfig {
  /// Creates a [FrameIntervalPhotoCapture].
  const FrameIntervalPhotoCapture({required this.frameCount});

  /// Number of frames between consecutive captures.
  final int frameCount;

  @override
  List<Object?> get props => [frameCount];
}
