import 'dart:async';

import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Follows one recording from the request on, to know why it never started.
///
/// The platform accepts a start before the camera is ready for it. When the
/// camera or the encoder then refuses, the reason only comes as an event, which
/// can be long before the app stops the recording and waits for the file.
final class RecordingStart {
  /// Follows the recording that is about to be requested on [events].
  RecordingStart(Stream<DuetCaptureEvent> events) {
    _subscription = events.listen(_onEvent);
  }

  late final StreamSubscription<DuetCaptureEvent> _subscription;
  CaptureError? _failure;
  bool _hasStarted = false;

  /// Why there is no recording, or null when it runs or may still start.
  CaptureError? get failure => _failure;

  /// Stops listening.
  Future<void> cancel() => _subscription.cancel();

  void _onEvent(DuetCaptureEvent event) {
    if (event is StateChanged && event.stateName == 'recording') {
      _hasStarted = true;
      _failure = null;
    }
    if (_hasStarted || _failure != null || event is! CaptureError) return;
    if (event is CameraUnavailable || _codes.contains(event.code)) {
      _failure = event;
    }
  }

  static const _codes = <String?>{
    DuetErrorCode.recordingError,
    DuetErrorCode.recordingFailed,
    DuetErrorCode.recordingStartFailed,
    DuetErrorCode.sessionError,
    DuetErrorCode.noCamera,
    DuetErrorCode.permissionDenied,
    DuetErrorCode.backgroundRecordingUnavailable,
    DuetErrorCode.unsupported,
    DuetErrorCode.operationError,
  };
}
