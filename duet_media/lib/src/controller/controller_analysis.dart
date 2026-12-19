import 'package:duet_media/src/controller/controller_recording.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Starts and stops the frame analysis and the frame streaming.
abstract class ControllerAnalysis extends ControllerRecording {
  /// Starts native frame analysis; see `DuetMedia.startFrameAnalysis`.
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]) async {
    await media.startFrameAnalysis(config);
    update((v) => v.copyWith(isAnalyzing: true));
  }

  /// Stops native frame analysis.
  Future<void> stopFrameAnalysis() async {
    await media.stopFrameAnalysis();
    update((v) => v.copyWith(isAnalyzing: false));
  }

  /// Suspends or resumes the analysis; see `DuetMedia.setAnalysisSuspended`.
  Future<void> setAnalysisSuspended({required bool suspended}) =>
      media.setAnalysisSuspended(suspended: suspended);

  /// What the analysis costs; see `DuetMedia.getPerfStats`.
  Future<List<DuetCameraPerfStats>> getPerfStats() => media.getPerfStats();

  /// Hot-swaps the detection model; see `DuetMedia.setDetectionModel`.
  Future<void> setDetectionModel(String modelPath) =>
      media.setDetectionModel(modelPath);

  /// Starts manual JPEG frame streaming.
  Future<void> startStreaming([
    DuetStreamConfig config = const DuetStreamConfig(),
  ]) async {
    await media.startStreaming(config);
    update((v) => v.copyWith(isStreaming: true));
  }

  /// Stops frame streaming.
  Future<void> stopStreaming() async {
    await media.stopStreaming();
    update((v) => v.copyWith(isStreaming: false));
  }
}
