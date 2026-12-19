import 'dart:async';

import 'package:duet_media/src/controller/reopen_camera.dart';
import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Brings the preview back after the camera was lost.
///
/// It first starts the preview again, and builds the session again when that is
/// not enough. Analysis and streaming are for the app to restart, in
/// [onRecovered]. `doc/cameras.md` has an example.
class DuetCameraRecovery {
  /// Creates a helper for [controller]. Call [start] to arm it.
  DuetCameraRecovery({
    required this.controller,
    this.maxAttempts = 3,
    this.backoff = const Duration(seconds: 2),
    Set<String>? recoverableCodes,
    this.onRecovering,
    this.onRecovered,
    this.onGaveUp,
  }) : recoverableCodes = recoverableCodes ?? defaultRecoverableCodes;

  /// The errors that mean the camera was lost. An interruption on iOS is not
  /// one of them, because iOS recovers from it by itself.
  static const Set<String> defaultRecoverableCodes = {
    DuetErrorCode.cameraDisconnected,
    DuetErrorCode.cameraError,
    DuetErrorCode.cameraPressureShutdown,
  };

  /// The controller whose session is guarded.
  final DuetCameraController controller;

  /// Maximum recovery attempts per loss before [onGaveUp].
  final int maxAttempts;

  /// Delay before the first attempt; doubles on each subsequent one.
  final Duration backoff;

  /// Error codes that trigger recovery.
  final Set<String> recoverableCodes;

  /// Called before each attempt with the 1-based attempt number.
  final void Function(int attempt)? onRecovering;

  /// Called when the preview is running again.
  final void Function()? onRecovered;

  /// Called with the first error when all failed; [start] arms it again.
  final void Function(CaptureError error)? onGaveUp;

  StreamSubscription<CaptureError>? _subscription;
  bool _recovering = false;
  bool _disposed = false;

  /// Whether the helper is currently armed.
  bool get isArmed => _subscription != null;

  /// Arms the helper. Idempotent.
  void start() {
    if (_disposed || _subscription != null) return;
    _subscription = controller.media.errorStream.listen((error) {
      if (_recovering || !recoverableCodes.contains(error.code)) return;
      unawaited(_recover(error));
    });
  }

  /// Disarms the helper without touching the controller.
  void stop() {
    unawaited(_subscription?.cancel());
    _subscription = null;
  }

  /// Disarms permanently. Does not dispose the controller.
  void dispose() {
    _disposed = true;
    stop();
  }

  /// Does nothing for a session the app had not opened.
  Future<void> _recover(CaptureError trigger) async {
    if (!controller.value.isInitialized || controller.isReplaced) return;
    _recovering = true;
    try {
      var delay = backoff;
      for (var attempt = 1; attempt <= maxAttempts; attempt++) {
        await Future<void>.delayed(delay);
        if (_subscription == null) return;
        onRecovering?.call(attempt);
        if (await reopenCamera(controller)) return onRecovered?.call();
        delay *= 2;
      }
      onGaveUp?.call(trigger);
      stop();
    } finally {
      _recovering = false;
    }
  }
}
