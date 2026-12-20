import 'dart:async';

import 'package:duet_media_platform_interface/src/channel/analysis_suspension.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/analysis_result.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/capture_event.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/stream_frame.dart';
import 'package:duet_media_platform_interface/src/channel/session_state.dart';
import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';
import 'package:flutter/services.dart' show PlatformException;

/// Receives what native code sends, and passes it on as models.
///
/// The streams stay open when a session ends, so a listener also hears the
/// next session.
final class ChannelEvents implements DuetMediaFlutterApi {
  /// Creates the receiver for the channels that end with [channelSuffix].
  ChannelEvents({required this.channelSuffix, required this.suspension}) {
    suspension.hasListener = () => _results.hasListener;
  }

  /// The ending of the channel names of the platform.
  final String channelSuffix;

  /// Pauses an analysis nobody watches.
  final AnalysisSuspension suspension;

  /// The state of the session.
  final session = SessionState();

  final _captures = StreamController<DuetCaptureEvent>.broadcast();
  final _frames = StreamController<DuetStreamFrame>.broadcast();
  final _rotations = StreamController<int>.broadcast();
  late final _results = StreamController<DuetAnalysisResult>.broadcast(
    onListen: suspension.update,
    onCancel: suspension.update,
  );
  bool _isConnected = false;

  /// The last display rotation, for a listener that came after it was sent.
  int? rotation;

  /// The events of the session.
  Stream<DuetCaptureEvent> get captures => _captures.stream;

  /// The results of the analysis.
  Stream<DuetAnalysisResult> get results => _results.stream;

  /// The streamed frames.
  Stream<DuetStreamFrame> get frames => _frames.stream;

  /// The changes of the display rotation.
  Stream<int> get rotations => _rotations.stream;

  /// Starts to receive. Does nothing when it already does.
  void connect() {
    if (_isConnected) return;
    _isConnected = true;
    DuetMediaFlutterApi.setUp(this, messageChannelSuffix: channelSuffix);
  }

  /// Stops receiving.
  void disconnect() {
    if (!_isConnected) return;
    _isConnected = false;
    DuetMediaFlutterApi.setUp(null, messageChannelSuffix: channelSuffix);
  }

  @override
  Future<void> onCaptureEvent(ApiCaptureEvent event) async {
    final model = event.toModel();
    if (model == null) return;
    session.apply(model);
    _captures.add(model);
  }

  /// Sends the [error] of a failed call to [captures]. The session goes on as
  /// it was before the call.
  void report(PlatformException error) => _captures.add(
    CaptureError(message: error.message ?? error.code, code: error.code),
  );

  @override
  Future<void> onAnalysisResult(ApiAnalysisResult result) async =>
      _results.add(result.toModel());

  @override
  Future<void> onStreamFrame(ApiStreamFrame frame) async =>
      _frames.add(frame.toModel());

  @override
  Future<void> onDeviceOrientationChanged(int displayRotationDegrees) async {
    rotation = displayRotationDegrees;
    _rotations.add(displayRotationDegrees);
  }
}
