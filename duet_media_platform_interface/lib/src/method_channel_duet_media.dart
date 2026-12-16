import 'package:duet_media_platform_interface/src/channel/analysis_suspension.dart';
import 'package:duet_media_platform_interface/src/channel/channel_analysis.dart';
import 'package:duet_media_platform_interface/src/channel/channel_controls.dart';
import 'package:duet_media_platform_interface/src/channel/channel_events.dart';
import 'package:duet_media_platform_interface/src/channel/channel_photos.dart';
import 'package:duet_media_platform_interface/src/channel/channel_platform.dart';
import 'package:duet_media_platform_interface/src/channel/channel_recording.dart';
import 'package:duet_media_platform_interface/src/channel/channel_session.dart';
import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:flutter/services.dart' show BinaryMessenger;

/// An implementation of `DuetMediaPlatform` that uses Pigeon-generated
/// type-safe bindings.
class MethodChannelDuetMedia extends ChannelPlatform
    with
        ChannelSession,
        ChannelRecording,
        ChannelPhotos,
        ChannelAnalysis,
        ChannelControls {
  /// Creates a [MethodChannelDuetMedia].
  ///
  /// The [messageChannelSuffix] must match the suffix used on the native
  /// side, for example `"android"` or `"ios"`, so that both directions use
  /// the same channel names.
  MethodChannelDuetMedia({
    DuetMediaHostApi? hostApi,
    BinaryMessenger? binaryMessenger,
    String messageChannelSuffix = '',
  }) : _messageChannelSuffix = messageChannelSuffix,
       hostApi =
           hostApi ??
           DuetMediaHostApi(
             binaryMessenger: binaryMessenger,
             messageChannelSuffix: messageChannelSuffix,
           );

  final String _messageChannelSuffix;

  @override
  final DuetMediaHostApi hostApi;

  @override
  late final events = ChannelEvents(
    channelSuffix: _messageChannelSuffix,
    suspension: AnalysisSuspension(setAnalysisSuspended),
  );
}
