import 'package:duet_media/src/media/media_photos.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Records video.
abstract class MediaRecording extends MediaPhotos {
  /// Starts recording video to file(s).
  ///
  /// [videoBitrate] is bits/second (null = platform default). When
  /// [maxDuration] is set, recording stops automatically after that long.
  /// Every file carries the microphone sound, both files of a dual
  /// recording included, and [VideoFileReady.hasAudio] reports it. Pass
  /// [audioEnabled] false to record video-only.
  /// [composite] (dual mode, Android) records BOTH cameras into one
  /// composited file - picture-in-picture or side-by-side - via the
  /// MediaCodec engine, sound included. One `videoFileReady` fires for the
  /// single output. iOS rejects with `unsupported` until the Metal
  /// compositor lands.
  ///
  /// [timelapseSpeed] (>= 1.0) records a timelapse: playback runs that
  /// many times faster than wall time (8.0 turns 8 minutes of capture
  /// into a 1-minute clip). Timelapse recordings are video-only -
  /// [audioEnabled] is ignored. Null records in real time.
  ///
  /// [background] (Android) keeps recording while the app is
  /// backgrounded, via a foreground service with an ongoing
  /// notification; the host app must declare the foreground-service
  /// permissions (see the README). Without it, backgrounding ends the
  /// recording - Android denies camera access to background apps. iOS
  /// ignores it and finalizes the clip on backgrounding instead.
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
  }) => platform.startRecording(
    outputDirectory: outputDirectory,
    videoBitrate: videoBitrate,
    maxDuration: maxDuration,
    audioEnabled: audioEnabled,
    codec: codec,
    engine: engine,
    timelapseSpeed: timelapseSpeed,
    composite: composite,
    background: background,
  );

  /// Pauses the current recording.
  Future<void> pauseRecording() => platform.pauseRecording();

  /// Resumes a paused recording.
  Future<void> resumeRecording() => platform.resumeRecording();

  /// Stops recording. Listen on `captureEventStream` for
  /// [VideoFileReady] events with the output file path(s).
  Future<void> stopRecording() => platform.stopRecording();
}
