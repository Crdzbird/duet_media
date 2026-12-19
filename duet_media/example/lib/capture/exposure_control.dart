import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';

/// Makes the picture brighter or darker. The value is the position of the
/// slider while it is dragged, and null the rest of the time.
final class ExposureControl extends SafeNotifier<double?> {
  factory ExposureControl(DuetCameraController controller, StatusLine status) =
      ExposureControl._;

  ExposureControl._(this._controller, this._status) : super(null);

  final DuetCameraController _controller;
  final StatusLine _status;

  /// Sends the offset once, when the drag ends. Sending every step would
  /// flood the platform channel.
  Future<void> apply(double offset) =>
      _status.guard('Exposure error', () async {
        value = null;
        await _controller.setExposureOffset(offset);
        _status.value = 'Exposure ${offset.toStringAsFixed(1)} EV';
      });
}
