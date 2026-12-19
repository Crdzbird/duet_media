part of 'duet_photo_capture_config.dart';

/// Capture a photo at a fixed time interval.
final class TimedPhotoCapture extends DuetPhotoCaptureConfig {
  /// Creates a [TimedPhotoCapture].
  const TimedPhotoCapture({required this.interval});

  /// Duration between consecutive photo captures.
  final Duration interval;

  @override
  List<Object?> get props => [interval];
}
