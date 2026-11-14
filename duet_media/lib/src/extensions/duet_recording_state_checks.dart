import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show
        DuetError,
        DuetPaused,
        DuetPreviewing,
        DuetRecording,
        DuetRecordingState;

/// Readable checks on a [DuetRecordingState], for code that holds the
/// state itself (from `DuetMedia.state` or `stateStream`) rather than a
/// `DuetCameraValue`.
extension DuetRecordingStateChecks on DuetRecordingState {
  /// A recording is active, running or paused.
  bool get isRecording => this is DuetRecording || this is DuetPaused;

  /// An active recording is paused.
  bool get isPaused => this is DuetPaused;

  /// The preview is running (a recording implies it).
  bool get isPreviewing => this is DuetPreviewing || isRecording;

  /// A recording can be started: previewing and not already recording.
  bool get canRecord => this is DuetPreviewing;

  /// The session is in the error state.
  bool get hasError => this is DuetError;
}
