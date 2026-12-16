import 'dart:async';

import 'package:duet_media_platform_interface/src/models/models.dart';

/// The state of the session, as native code reports it.
final class SessionState {
  final _changes = StreamController<DuetRecordingState>.broadcast();
  DuetRecordingState _current = const DuetUninitialized();

  /// The state now.
  DuetRecordingState get current => _current;

  /// Every new state.
  Stream<DuetRecordingState> get changes => _changes.stream;

  /// Moves to [next]. Listeners only hear a state that is new.
  void change(DuetRecordingState next) {
    if (next == _current) return;
    _current = next;
    _changes.add(next);
  }

  /// Moves to the state that [event] stands for, if it stands for one.
  void apply(DuetCaptureEvent event) {
    if (event is StateChanged) {
      final next = _named(event.stateName);
      if (next != null) change(next);
    }
    if (event is CaptureError && !_harmlessCodes.contains(event.code)) {
      change(DuetError(message: event.message, code: event.code));
    }
  }

  /// Reads the names of Android and of Apple platforms. A name that is not
  /// a state of the session, such as `autoCapturing`, gives null.
  static DuetRecordingState? _named(String name) => switch (name) {
    'uninitialized' => const DuetUninitialized(),
    'idle' || 'initialized' => const DuetInitialized(),
    'preview' || 'previewing' => const DuetPreviewing(),
    'recording' => const DuetRecording(),
    'paused' => const DuetPaused(),
    _ => null,
  };

  /// Errors after which the session goes on as before: a torch that is
  /// missing must not make a running recording look broken. A code that is not
  /// listed counts as serious, and the next state from native code corrects a
  /// false alarm.
  static const _harmlessCodes = <String?>{
    DuetErrorCode.recordingInfo,
    DuetErrorCode.dualConfigurationDowngraded,
    DuetErrorCode.malformedEvent,
    DuetErrorCode.modelLoadFailed,
    DuetErrorCode.streamCameraUnavailable,
    DuetErrorCode.autoCaptureError,
    DuetErrorCode.photoCaptureFailed,
    DuetErrorCode.unsupported,
    DuetErrorCode.operationError,
    DuetErrorCode.cameraInterrupted,
    DuetErrorCode.cameraRuntimeError,
  };
}
