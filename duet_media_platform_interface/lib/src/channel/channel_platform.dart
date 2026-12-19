import 'package:duet_media_platform_interface/src/channel/channel_events.dart';
import 'package:duet_media_platform_interface/src/duet_media_platform.dart';
import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// What every call over the platform channel needs.
abstract class ChannelPlatform extends DuetMediaPlatform {
  /// Sends the calls to native code.
  DuetMediaHostApi get hostApi;

  /// Receives what native code sends back.
  ChannelEvents get events;

  /// Runs [command] and then moves the session to [onSuccess].
  ///
  /// A command that fails leaves the state alone: the session is as it was
  /// before, and native code reports any failure that does change it.
  Future<void> run(
    Future<void> Function() command, {
    DuetRecordingState? onSuccess,
  }) async {
    await command();
    if (onSuccess != null) events.session.change(onSuccess);
  }
}
