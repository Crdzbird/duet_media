import 'package:duet_media/src/controller/controller_photos.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Records video, and times the recording.
abstract class ControllerRecording extends ControllerPhotos {
  final Stopwatch _recordingClock = Stopwatch();
  bool _backgroundRecording = false;

  /// How long the current recording has been running, not counting time
  /// spent paused. Zero when nothing is recording.
  ///
  /// Driven by the native state, so a recording that was started by a
  /// detection or stopped by a duration limit is timed like a manual one.
  /// Read it from a ticker to draw a recording timer:
  ///
  /// ```dart
  /// Stream.periodic(const Duration(seconds: 1))
  ///     .map((_) => controller.recordingElapsed);
  /// ```
  Duration get recordingElapsed => _recordingClock.elapsed;

  /// Whether the active recording was started with a `background`
  /// configuration, and so is meant to survive the app being hidden.
  bool get keepsRecordingInBackground => _backgroundRecording;

  @override
  void onState(DuetRecordingState state) {
    super.onState(state);
    if (state is DuetRecording) {
      _recordingClock.start();
      return;
    }
    _recordingClock.stop();
    if (state is DuetPaused) return;
    _recordingClock.reset();
    _backgroundRecording = false;
  }

  /// Starts recording; see `DuetMedia.startRecording`.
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
  }) async {
    await media.startRecording(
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
    _backgroundRecording = background != null;
  }

  /// Pauses the active recording.
  Future<void> pauseRecording() => media.pauseRecording();

  /// Resumes a paused recording.
  Future<void> resumeRecording() => media.resumeRecording();

  /// Stops the active recording (`DuetCameraValue.lastVideoPath` carries
  /// the finalized file once `videoFileReady` arrives).
  Future<void> stopRecording() => media.stopRecording();

  /// Stops recording and completes with the finished file; see
  /// `DuetMedia.stopRecordingAndAwaitFile`.
  Future<VideoFileReady> stopRecordingAndAwaitFile({
    Duration timeout = const Duration(seconds: 10),
  }) => media.stopRecordingAndAwaitFile(timeout: timeout);

  /// Stops recording and completes with the first [count] finished files;
  /// see `DuetMedia.stopRecordingAndAwaitFiles`. Pass `count: 2` for a
  /// dual-camera recording that is not composited.
  Future<List<VideoFileReady>> stopRecordingAndAwaitFiles({
    required int count,
    Duration timeout = const Duration(seconds: 10),
  }) => media.stopRecordingAndAwaitFiles(count: count, timeout: timeout);

  /// Records for [duration] and completes with the finished file.
  Future<VideoFileReady> recordFor(
    Duration duration, {
    bool audioEnabled = true,
  }) => media.recordFor(duration, audioEnabled: audioEnabled);
}
