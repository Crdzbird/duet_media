import 'package:duet_media_platform_interface/src/models/models.dart';

/// The video recording of a platform.
abstract interface class RecordingCalls {
  /// Starts recording video to file(s).
  ///
  /// If [outputDirectory] is provided, files are saved there. Otherwise
  /// the platform's default temporary directory is used.
  ///
  /// [videoBitrate] is bits/second (null = platform default). When
  /// [maxDuration] is set, recording stops automatically after that long,
  /// emitting the usual file-ready events. [audioEnabled] false records
  /// video-only; otherwise every file carries the microphone sound (both
  /// files in dual mode), as `VideoFileReady.hasAudio` reports.
  Future<void> startRecording({
    String? outputDirectory,
    int? videoBitrate,
    Duration? maxDuration,
    bool audioEnabled = true,
    DuetVideoCodec codec = DuetVideoCodec.h264,
    DuetRecordingEngine engine = DuetRecordingEngine.mediaRecorder,
    double? timelapseSpeed,
    DuetCompositeConfig? composite,
    DuetBackgroundRecording? background,
  });

  /// Pauses the current recording.
  Future<void> pauseRecording();

  /// Resumes a paused recording.
  Future<void> resumeRecording();

  /// Stops recording. Emits [VideoFileReady] events on
  /// `captureEventStream` with the file path(s).
  Future<void> stopRecording();
}
