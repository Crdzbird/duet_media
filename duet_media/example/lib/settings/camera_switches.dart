import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/status_line.dart';

/// The torch and the focus and exposure locks.
///
/// The controller keeps all three in its value, so nothing is stored here.
final class CameraSwitches {
  factory CameraSwitches(DuetCameraController controller, StatusLine status) =
      CameraSwitches._;

  CameraSwitches._(this._controller, this._status);

  final DuetCameraController _controller;
  final StatusLine _status;

  Future<void> setTorch({required bool enabled}) => _run(
    enabled ? 'Torch on' : 'Torch off',
    () => _controller.setTorch(enabled: enabled),
  );

  Future<void> lockFocus({required bool locked}) => _run(
    locked ? 'Focus locked' : 'Focus auto',
    () => _controller.setFocusMode(
      locked ? DuetFocusMode.locked : DuetFocusMode.auto,
    ),
  );

  Future<void> lockExposure({required bool locked}) => _run(
    locked ? 'Exposure locked' : 'Exposure auto',
    () => _controller.setExposureMode(
      locked ? DuetExposureMode.locked : DuetExposureMode.auto,
    ),
  );

  Future<void> _run(String label, Future<void> Function() action) =>
      _status.guard('$label failed', () async {
        await action();
        _status.value = label;
      });
}
