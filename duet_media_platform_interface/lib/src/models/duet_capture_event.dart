import 'package:duet_media_platform_interface/src/models/duet_camera_loss_reason.dart';
import 'package:equatable/equatable.dart';

part 'events/duet_camera_available.dart';
part 'events/duet_camera_unavailable.dart';
part 'events/duet_capture_error.dart';
part 'events/duet_capture_info.dart';
part 'events/duet_photo_captured.dart';
part 'events/duet_state_changed.dart';
part 'events/duet_video_file_ready.dart';

/// Events emitted by the native camera session, received on
/// `DuetMediaPlatform.captureEventStream`.
sealed class DuetCaptureEvent extends Equatable {
  const DuetCaptureEvent();

  @override
  List<Object?> get props => const [];
}
