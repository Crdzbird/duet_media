import 'dart:async';

import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Automatic recovery from fatal camera loss (roadmap F4.2).
///
/// The native sessions already emit typed events when a camera dies —
/// [DuetErrorCode.cameraDisconnected], [DuetErrorCode.cameraError],
/// [DuetErrorCode.cameraPressureShutdown] — but every app used to
/// reinvent the same reaction state machine. This helper watches a
/// [DuetCameraController]'s event stream and runs the documented
/// two-level flow:
///
/// 1. **Soft** — `startPreview()`. Android disconnects tear the session
///    down to the `initialized` state, so re-arming the preview is the
///    complete fix for the common case (USB camera unplugged/replugged,
///    camera briefly claimed by another app).
/// 2. **Hard** — [DuetCameraController.reinitialize] (full native
///    teardown + replay of the last `initialize`) followed by
///    `startPreview()`, for losses the session did not survive.
///
/// Each recovery attempt escalates soft → hard; attempts are spaced by
/// [backoff] (doubled each retry) up to [maxAttempts], after which
/// [onGaveUp] fires and the helper disarms until [start] is called
/// again. Analysis and streaming are NOT restarted — their configuration
/// is app-specific; restart them from [onRecovered] if desired.
///
/// ```dart
/// final recovery = DuetCameraRecovery(
///   controller: controller,
///   onRecovered: () => controller.startFrameAnalysis(myConfig),
/// )..start();
/// // ... later:
/// recovery.dispose();
/// ```
class DuetCameraRecovery {
  /// Creates a recovery helper for [controller]. Call [start] to arm it.
  DuetCameraRecovery({
    required this.controller,
    this.maxAttempts = 3,
    this.backoff = const Duration(seconds: 2),
    Set<String>? recoverableCodes,
    this.onRecovering,
    this.onRecovered,
    this.onGaveUp,
  }) : recoverableCodes = recoverableCodes ?? defaultRecoverableCodes;

  /// Codes treated as a recoverable camera loss by default.
  ///
  /// [DuetErrorCode.cameraInterrupted] and
  /// [DuetErrorCode.cameraRuntimeError] are deliberately absent: iOS
  /// resumes those natively where possible, and reacting to them here
  /// would race that built-in recovery.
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

  /// Called with the triggering error after [maxAttempts] failures; the
  /// helper is disarmed until [start] is called again.
  final void Function(CaptureError error)? onGaveUp;

  StreamSubscription<DuetCaptureEvent>? _subscription;
  bool _recovering = false;
  bool _disposed = false;

  /// Whether the helper is currently armed.
  bool get isArmed => _subscription != null;

  /// Arms the helper. Idempotent.
  void start() {
    if (_disposed || _subscription != null) return;
    _subscription = controller.media.captureEventStream.listen((event) {
      if (event is CaptureError &&
          recoverableCodes.contains(event.code) &&
          !_recovering) {
        unawaited(_recover(event));
      }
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

  Future<void> _recover(CaptureError trigger) async {
    // Only recover sessions the app actually had running: an error
    // before initialize (or after dispose) is not ours to fix.
    if (!controller.value.isInitialized) return;
    _recovering = true;
    try {
      var delay = backoff;
      for (var attempt = 1; attempt <= maxAttempts; attempt++) {
        await Future<void>.delayed(delay);
        if (_disposed || _subscription == null) return;
        onRecovering?.call(attempt);
        // Soft first: Android camera loss drops the session to
        // `initialized`, where re-arming the preview is sufficient.
        try {
          await controller.startPreview();
          onRecovered?.call();
          return;
        } on Exception {
          // Fall through to the hard path.
        }
        try {
          await controller.reinitialize();
          await controller.startPreview();
          onRecovered?.call();
          return;
        } on Exception {
          // Next attempt after a longer backoff.
        }
        delay *= 2;
      }
      onGaveUp?.call(trigger);
      stop();
    } finally {
      _recovering = false;
    }
  }
}
