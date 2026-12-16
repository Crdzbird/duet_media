import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// The iOS and macOS implementation of [DuetMediaPlatform].
///
/// Uses the Pigeon-generated [DuetMediaHostApi] with the `darwin` channel
/// suffix.
class DuetMediaDarwin extends MethodChannelDuetMedia {
  /// Creates a [DuetMediaDarwin].
  DuetMediaDarwin()
    : super(
        hostApi: DuetMediaHostApi(messageChannelSuffix: 'darwin'),
        messageChannelSuffix: 'darwin',
      );

  /// Registers this class as the default instance of [DuetMediaPlatform].
  static void registerWith() {
    DuetMediaPlatform.instance = DuetMediaDarwin();
  }
}
