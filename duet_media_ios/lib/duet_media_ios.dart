import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// The iOS implementation of [DuetMediaPlatform].
///
/// Uses Pigeon-generated [DuetMediaHostApi] with the `duet_media_ios`
/// channel suffix.
class DuetMediaIOS extends MethodChannelDuetMedia {
  /// Creates a [DuetMediaIOS].
  DuetMediaIOS()
      : super(
          hostApi: DuetMediaHostApi(
            messageChannelSuffix: 'ios',
          ),
          messageChannelSuffix: 'ios',
        );

  /// Registers this class as the default instance of [DuetMediaPlatform].
  static void registerWith() {
    DuetMediaPlatform.instance = DuetMediaIOS();
  }
}
