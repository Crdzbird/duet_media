import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:duet_media_example/settings/auto_capture_plan.dart';

/// Takes photos on its own. They arrive on `photoStream`, like the photos
/// taken with the button.
final class AutoCapture extends SafeNotifier<AutoCapturePlan> {
  factory AutoCapture(DuetCameraController controller, StatusLine status) =
      AutoCapture._;

  AutoCapture._(this._controller, this._status)
    : super(const AutoCapturePlan());

  final DuetCameraController _controller;
  final StatusLine _status;

  Future<void> toggle() => value.isRunning ? _stop() : _start();

  Future<void> _start() => _status.guard('Auto-capture error', () async {
    await _controller.media.startAutoCapture(value.config);
    value = value.copyWith(isRunning: true);
    _status.value = 'Auto-capture started';
  });

  Future<void> _stop() => _status.guard('Auto-capture error', () async {
    await _controller.media.stopAutoCapture();
    value = value.copyWith(isRunning: false);
    _status.value = 'Auto-capture stopped';
  });
}
