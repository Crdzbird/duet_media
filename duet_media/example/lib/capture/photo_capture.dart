import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';

/// Takes photos. The value is the flash mode of the next photo; a camera
/// without a flash ignores it.
final class PhotoCapture extends SafeNotifier<DuetFlashMode> {
  factory PhotoCapture(DuetCameraController controller, StatusLine status) =
      PhotoCapture._;

  PhotoCapture._(this._controller, this._status) : super(DuetFlashMode.off);

  final DuetCameraController _controller;
  final StatusLine _status;

  /// Goes from off to auto to always, and back to off.
  void nextFlashMode() {
    const modes = DuetFlashMode.values;
    value = modes[(value.index + 1) % modes.length];
  }

  Future<void> take() => _status.guard('Photo error', () async {
    final path = await _controller.takePicture(flash: value);
    _status.value = 'Photo: $path';
  });
}
