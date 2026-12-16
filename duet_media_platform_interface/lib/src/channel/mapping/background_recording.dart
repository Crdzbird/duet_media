import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes the notification of a background recording for the host.
extension BackgroundRecordingToApi on DuetBackgroundRecording {
  /// This value as the host takes it.
  ApiBackgroundRecordingConfig toApi() => ApiBackgroundRecordingConfig(
    notificationTitle: notificationTitle,
    notificationText: notificationText,
    notificationIcon: notificationIcon,
  );
}
