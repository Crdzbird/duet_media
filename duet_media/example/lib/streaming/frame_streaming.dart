import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:duet_media_example/streaming/stream_config_summary.dart';

/// Streams the camera as JPEG frames, ready to show or to send to a server.
/// The value is the configuration of the next start.
final class FrameStreaming extends SafeNotifier<DuetStreamConfig> {
  factory FrameStreaming(DuetCameraController controller, StatusLine status) =
      FrameStreaming._;

  FrameStreaming._(this._controller, this._status)
    : super(const DuetStreamConfig(camera: DuetDetectionCamera.both));

  final DuetCameraController _controller;
  final StatusLine _status;

  Future<void> toggle() => _status.guard(
    'Stream error',
    _controller.value.isStreaming ? _stop : _start,
  );

  Future<void> _start() async {
    await _controller.startStreaming(value);
    _status.value = 'Streaming ${value.summary}';
  }

  Future<void> _stop() async {
    await _controller.stopStreaming();
    _status.value = 'Manual stream off';
  }
}
