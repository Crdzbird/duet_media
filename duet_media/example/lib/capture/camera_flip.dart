import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:flutter/widgets.dart';

/// Switches a single session between the front and the back camera. The
/// value is true while the switch runs.
///
/// The session and its texture stay open. Detection and streaming stop,
/// because their settings belong to one lens.
final class CameraFlip extends SafeNotifier<bool> {
  factory CameraFlip(DuetCameraController controller, StatusLine status) =
      CameraFlip._;

  CameraFlip._(this._controller, this._status) : super(false);

  final DuetCameraController _controller;
  final StatusLine _status;

  Future<void> flip() async {
    if (value) return;
    value = true;
    await _status.guard('Switch error', () async {
      await _controller.flipCamera();
      final lens = _controller.value.activeCamera?.lensDirection.name;
      _status.value = 'Switched to $lens camera';
    });
    await _nextFrame();
    value = false;
  }

  /// Waits until the preview was drawn with the rotation and mirroring of
  /// the new camera. Without this the first picture could flash upside down.
  Future<void> _nextFrame() => WidgetsBinding.instance.endOfFrame;
}
