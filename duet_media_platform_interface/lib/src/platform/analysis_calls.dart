import 'package:duet_media_platform_interface/src/models/models.dart';

/// The frame analysis and the frame streaming of a platform.
abstract interface class AnalysisCalls {
  /// Starts native-side frame analysis (motion + optional human detection).
  ///
  /// Results are delivered on [analysisStream] without sending pixel
  /// data across the platform channel - detection runs entirely in
  /// native code on the camera thread. See [DuetFrameAnalysisConfig] for
  /// the available knobs and their defaults.
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]);

  /// Stops native-side frame analysis.
  Future<void> stopFrameAnalysis();

  /// Hot-swaps the object-detection model on every active analyzer
  /// without restarting analysis.
  Future<void> setDetectionModel(String modelPath);

  /// Suspends or resumes analysis without unloading the model.
  Future<void> setAnalysisSuspended({required bool suspended});

  /// Rolling analysis-path measurements per analyzing camera (empty while
  /// no frame analysis runs). Cheap lock-free snapshots - poll at ~1 Hz
  /// for perf overlays or benchmarking.
  Future<List<DuetCameraPerfStats>> getPerfStats();

  /// Stream of frame analysis results (motion/human detection).
  Stream<DuetAnalysisResult> get analysisStream;

  /// Starts streaming JPEG frames to [streamFrameStream], independent of
  /// detection. Replaces any active stream configuration.
  ///
  /// With the default config ([DuetStreamConfig.duration] null) the
  /// stream runs until `stopStreaming`; set a duration to auto-stop.
  Future<void> startStreaming([DuetStreamConfig config]);

  /// Stops frame streaming (manual or detection-triggered).
  Future<void> stopStreaming();

  /// Stream of JPEG frames emitted while streaming is active.
  Stream<DuetStreamFrame> get streamFrameStream;
}
