import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/status_line.dart';

/// Reports zoom changes, and zooms smoothly with one tap.
///
/// The preview handles the pinch gesture. The controller keeps the last
/// zoom level, so this class only has to watch its value.
final class ZoomControl {
  factory ZoomControl(DuetCameraController controller, StatusLine status) =
      ZoomControl._;

  ZoomControl._(this._controller, this._status)
    : _shown = _controller.value.zoom {
    _controller.addListener(_onCamera);
  }

  final DuetCameraController _controller;
  final StatusLine _status;
  double _shown;

  void _onCamera() {
    final zoom = _controller.value.zoom;
    if (zoom == _shown) return;
    _shown = zoom;
    _status.value = 'Zoom ${zoom.toStringAsFixed(1)}x';
  }

  /// Moves to 3x, or back to 1x, over 800 milliseconds. The camera does
  /// the steps in between.
  Future<void> ramp() => _status.guard('Zoom error', () async {
    final target = _controller.value.zoom > 1.5 ? 1.0 : 3.0;
    const duration = Duration(milliseconds: 800);
    await _controller.setZoom(target, ramp: duration);
    _status.value = 'Ramping zoom to ${target.toStringAsFixed(0)}x...';
  });

  void dispose() => _controller.removeListener(_onCamera);
}
