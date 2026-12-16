import 'package:equatable/equatable.dart';

part 'duet_frame_interval_photo_capture.dart';
part 'duet_timed_photo_capture.dart';

/// Configuration for automatic photo capture during recording.
sealed class DuetPhotoCaptureConfig extends Equatable {
  const DuetPhotoCaptureConfig();

  @override
  List<Object?> get props => const [];
}
