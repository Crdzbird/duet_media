import 'package:duet_media/src/controller/controller_start.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Moves a session to another camera.
abstract class ControllerSwitch extends ControllerStart {
  /// Switches the active camera in place; see `DuetMedia.switchCamera`.
  ///
  /// Calls are serialized: a switch requested while another is in flight
  /// starts only after the first one settles, so a double tap on a flip
  /// button cannot overlap two native switches. Zoom, exposure offset and
  /// the focus and exposure locks are per-camera, so their tracked values
  /// return to the defaults the new camera starts with.
  Future<void> switchCamera(String cameraId) {
    final next = _switchQueue.then((_) => _switchCameraNow(cameraId));
    _switchQueue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _switchQueue = Future<void>.value();

  /// Switches to the first camera facing the other way: back to front, or
  /// front to back.
  ///
  /// Fails with a [StateError] before `initialize`, and when the device has no
  /// camera facing the other way.
  Future<void> flipCamera() async {
    final current = value.activeCamera;
    final capabilities = value.capabilities;
    if (current == null || capabilities == null) {
      throw StateError('flipCamera() before a successful initialize()');
    }
    final other = current.lensDirection == DuetLensDirection.front
        ? DuetLensDirection.back
        : DuetLensDirection.front;
    final target = capabilities.cameraFacing(other);
    if (target == null) {
      throw StateError('This device has no ${other.name}-facing camera');
    }
    await switchCamera(target.id);
  }

  Future<void> _switchCameraNow(String cameraId) async {
    await media.switchCamera(cameraId);
    update(
      (v) => v.copyWith(
        activeCameraId: cameraId,
        isAnalyzing: false,
        isStreaming: false,
        zoom: 1,
        exposureOffset: 0,
        focusLocked: false,
        exposureLocked: false,
      ),
    );
  }
}
