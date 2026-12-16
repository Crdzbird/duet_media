import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/status_line.dart';

/// Writes every capture event to the [StatusLine].
///
/// The event stream carries what the camera reports on its own: finished
/// files, photos taken by a detection or by the automatic capture, errors
/// and notices such as a thermal slowdown.
final class CaptureEventLog {
  factory CaptureEventLog(DuetCameraController controller, StatusLine status) =
      CaptureEventLog._;

  CaptureEventLog._(this._controller, this._status) {
    _events = _controller.media.captureEventStream.listen(_onEvent);
  }

  final DuetCameraController _controller;
  final StatusLine _status;
  late final StreamSubscription<DuetCaptureEvent> _events;

  /// Events before the controller is initialized come from the benchmark,
  /// which runs sessions of its own.
  void _onEvent(DuetCaptureEvent event) {
    if (!_controller.value.isInitialized) return;
    _status.value = _describe(event);
  }

  String _describe(DuetCaptureEvent event) => switch (event) {
    VideoFileReady(:final filePath, :final cameraId) =>
      'Video saved (cam $cameraId): $filePath',
    PhotoCaptured(:final filePath, :final cameraId) =>
      'Photo (cam $cameraId): $filePath',
    StateChanged(:final stateName) => 'State: $stateName',
    CaptureError(:final message, :final code) => 'Error [$code]: $message',
    CaptureInfo(:final message) => 'Info: $message',
  };

  void dispose() => unawaited(_events.cancel());
}
