import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:duet_media_example/setup/camera_permissions.dart';
import 'package:duet_media_example/setup/setup_options.dart';

/// Opens the camera session and starts and stops its preview.
///
/// The demo opens the session and starts the preview with two buttons, to
/// show both steps. An app that wants a live camera at once can call
/// `controller.start()` or `controller.startDual()` instead.
final class SessionSetup extends SafeNotifier<SetupOptions> {
  factory SessionSetup(DuetCameraController controller, StatusLine status) =
      SessionSetup._;

  SessionSetup._(this._controller, this._status) : super(const SetupOptions());

  final DuetCameraController _controller;
  final StatusLine _status;

  /// Asks which cameras the device has. This needs no permission and no
  /// open session.
  Future<void> loadCapabilities() => _status.guard('Error', () async {
    final found = await _controller.media.queryDeviceCapabilities();
    value = value.copyWith(capabilities: found);
    final dual = found.supportsDualCamera ? ', dual supported' : '';
    _status.value = '${found.cameras.length} camera(s) found$dual';
  });

  /// Chooses between one camera and two for the next session.
  void selectDual({required bool isDual}) =>
      value = value.copyWith(isDual: isDual);

  /// Chooses the frame rate for the next single session.
  void selectFps(int fps) => value = value.copyWith(fps: fps);

  /// Opens the chosen session. The preview is not running yet.
  Future<void> initialize() => _status.guard('Init error', () async {
    final mode = value.mode;
    if (mode == null) {
      _status.value = 'No cameras available';
      return;
    }
    if (!await requestCameraPermissions()) {
      _status.value = 'Camera/microphone permission denied';
      return;
    }
    await _controller.initialize(
      mode: mode,
      primaryResolution: value.resolution,
      secondaryResolution: value.isDual ? value.resolution : null,
    );
    _status.value = value.isDual ? 'Dual mode ready' : 'Single mode ready';
  });

  Future<void> startPreview() => _status.guard('Preview error', () async {
    await _controller.startPreview();
    _status.value = 'Previewing';
  });

  Future<void> stopPreview() => _status.guard('Stop preview error', () async {
    await _controller.stopPreview();
    _status.value = 'Stopped';
  });
}
