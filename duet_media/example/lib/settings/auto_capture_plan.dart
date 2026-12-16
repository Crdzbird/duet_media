import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/settings/auto_capture_mode.dart';

/// The chosen automatic capture, and whether it is running.
final class AutoCapturePlan {
  const factory AutoCapturePlan({
    AutoCaptureMode mode,
    int seconds,
    int frames,
    bool isRunning,
  }) = AutoCapturePlan._;

  const AutoCapturePlan._({
    this.mode = AutoCaptureMode.timed,
    this.seconds = 5,
    this.frames = 30,
    this.isRunning = false,
  });

  final AutoCaptureMode mode;
  final int seconds;
  final int frames;
  final bool isRunning;

  /// The configuration the plugin takes for this plan.
  DuetPhotoCaptureConfig get config => switch (mode) {
    AutoCaptureMode.timed => TimedPhotoCapture(
      interval: Duration(seconds: seconds),
    ),
    AutoCaptureMode.frameInterval => FrameIntervalPhotoCapture(
      frameCount: frames,
    ),
  };

  AutoCapturePlan copyWith({
    AutoCaptureMode? mode,
    int? seconds,
    int? frames,
    bool? isRunning,
  }) => AutoCapturePlan(
    mode: mode ?? this.mode,
    seconds: seconds ?? this.seconds,
    frames: frames ?? this.frames,
    isRunning: isRunning ?? this.isRunning,
  );
}
