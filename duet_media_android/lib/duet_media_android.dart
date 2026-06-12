import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// The Android implementation of [DuetMediaPlatform].
///
/// Uses Pigeon-generated [DuetMediaHostApi] with the `duet_media_android`
/// channel suffix.
class DuetMediaAndroid extends MethodChannelDuetMedia {
  /// Creates a [DuetMediaAndroid].
  DuetMediaAndroid()
      : super(
          hostApi: DuetMediaHostApi(
            messageChannelSuffix: 'android',
          ),
          messageChannelSuffix: 'android',
        );

  /// Registers this class as the default instance of [DuetMediaPlatform].
  static void registerWith() {
    DuetMediaPlatform.instance = DuetMediaAndroid();
  }
}
