import 'package:duet_media_platform_interface/src/models/duet_error_code.dart';
import 'package:equatable/equatable.dart';

/// Keeps a recording running while the app is in the background.
///
/// **Android**: the platform denies camera access to background apps, so
/// surviving a backgrounding requires a foreground service with a
/// visible, ongoing notification — the fields here configure it. The
/// service starts with the recording (Android 12+ forbids starting a
/// camera-type service from the background, so it cannot be deferred to
/// the moment the app pauses) and stops when the recording ends by any
/// path, including auto-stop and thermal shutdown.
///
/// The host app must declare the foreground-service permissions; see the
/// "Recording in the background" section of the plugin README. Without
/// them the platform rejects the service and `startRecording` fails with
/// [DuetErrorCode.backgroundRecordingUnavailable] rather than recording
/// something the system will kill.
///
/// **iOS**: ignored. AVFoundation suspends capture when an app
/// backgrounds and offers no exemption for camera capture, so passing
/// this changes nothing — a recording in progress is finalized instead
/// (see [DuetErrorCode.recordingFinalizedInBackground]) so the clip
/// stays playable rather than being lost to a suspended writer.
final class DuetBackgroundRecording extends Equatable {
  /// Creates a background-recording configuration.
  const DuetBackgroundRecording({
    required this.notificationTitle,
    this.notificationText,
    this.notificationIcon,
  });

  /// Title of the ongoing notification.
  final String notificationTitle;

  /// Body text of the ongoing notification.
  final String? notificationText;

  /// Name of a drawable in the host app to use as the notification's
  /// small icon (for example `'ic_recording'`).
  ///
  /// Notification small icons should be white-on-transparent; a launcher
  /// icon renders as a solid blob. Falls back to a system camera icon
  /// when null or unresolvable.
  final String? notificationIcon;

  @override
  List<Object?> get props => [
    notificationTitle,
    notificationText,
    notificationIcon,
  ];
}
