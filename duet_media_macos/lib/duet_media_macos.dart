import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// The macOS implementation of [DuetMediaPlatform].
///
/// Uses Pigeon-generated [DuetMediaHostApi] with the `duet_media_macos`
/// channel suffix.
class DuetMediaMacOS extends MethodChannelDuetMedia {
  /// Creates a [DuetMediaMacOS].
  DuetMediaMacOS()
      : super(
          hostApi: DuetMediaHostApi(
            messageChannelSuffix: 'macos',
          ),
          messageChannelSuffix: 'macos',
        );

  /// Registers this class as the default instance of [DuetMediaPlatform].
  static void registerWith() {
    DuetMediaPlatform.instance = DuetMediaMacOS();
  }
}
