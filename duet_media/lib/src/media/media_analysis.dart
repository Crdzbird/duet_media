import 'package:duet_media/src/media/media_finished_files.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Finds motion, people and objects in the camera frames.
abstract class MediaAnalysis extends MediaFinishedFiles {
  /// Starts native-side frame analysis for motion/human detection.
  ///
  /// Detection runs entirely in native code on the camera thread.
  /// Results are emitted on [analysisStream] - no pixel data crosses
  /// the platform channel.
  ///
  /// When [DuetFrameAnalysisConfig.modelPath] points to a TFLite
  /// object-detection model, native runs it on analyzed frames;
  /// detections appear on [analysisStream] and auto-trigger whatever
  /// [DuetFrameAnalysisConfig.actions] enables - any combination of
  /// photo, recording, and streaming, each targeting the camera that
  /// detected. See [DuetFrameAnalysisConfig] for every knob and its
  /// default; the no-argument call runs motion-only analysis on the
  /// back camera.
  ///
  /// Detection-triggered streaming stops
  /// [DuetStreamConfig.duration] after the last detection (each new
  /// detection extends the window; null uses the native 10-second
  /// default). Detection-triggered recording stops
  /// [DuetDetectionActions.recordingDuration] after the last detection
  /// (null records until stopped manually).
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]) => platform.startFrameAnalysis(config);

  /// Stops native-side frame analysis.
  Future<void> stopFrameAnalysis() => platform.stopFrameAnalysis();

  /// Hot-swaps the object-detection model on every active analyzer
  /// without restarting analysis (or the preview, or motion detection).
  ///
  /// The load runs on the analyzer's worker thread: analysis keeps
  /// running on the old model until the swap lands, and the returned
  /// future resolves once the new model is live. On a failed load the
  /// previous model keeps running (the native swap is atomic) and the
  /// future completes with a `model_load_failed` error; with no active
  /// analysis it completes with `no_analysis`. In dual mode the swap
  /// applies to both analyzers. The consecutive-hit filter resets -
  /// class ids change meaning with the model - but tracker state in
  /// overlays is unaffected (track ids persist through the swap).
  ///
  /// Not supported on macOS (no object detection there).
  Future<void> setDetectionModel(String modelPath) =>
      platform.setDetectionModel(modelPath);

  /// Suspends or resumes frame analysis without unloading the model, so
  /// resuming is immediate. Set `suspendWhenIdle` on the analysis config
  /// to have this driven automatically by whether anything is listening.
  Future<void> setAnalysisSuspended({required bool suspended}) =>
      platform.setAnalysisSuspended(suspended: suspended);

  /// Stream of motion/human detection results from native analysis.
  Stream<DuetAnalysisResult> get analysisStream => platform.analysisStream;

  /// Detections only: analysis results where the model actually matched
  /// something, so a UI does not have to filter empty frames itself.
  ///
  /// Stays empty without a model. Motion, people and low light are on
  /// [analysisStream].
  Stream<DuetAnalysisResult> get detectionStream =>
      analysisStream.where((r) => r.objectDetected);

  /// Rolling analysis-path measurements per analyzing camera (empty while
  /// no frame analysis runs): analyzed/dropped frame counters, analyzed
  /// fps, and per-stage costs. Poll at ~1 Hz for a perf overlay or
  /// benchmarking - the counters are lock-free and always on.
  Future<List<DuetCameraPerfStats>> getPerfStats() => platform.getPerfStats();
}
