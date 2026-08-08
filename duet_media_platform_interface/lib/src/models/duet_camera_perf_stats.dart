import 'package:equatable/equatable.dart';

/// Rolling analysis-path measurements for one camera stream.
///
/// Delivered by `DuetMediaPlatform.getPerfStats()` — the measurement
/// surface behind the optimization roadmap's "no perf change without
/// numbers" gate. All timing values are exponential moving averages in
/// microseconds; counters reset when frame analysis (re)starts.
final class DuetCameraPerfStats extends Equatable {
  /// Creates a [DuetCameraPerfStats].
  const DuetCameraPerfStats({
    required this.cameraId,
    required this.analyzedFrames,
    required this.droppedFrames,
    required this.analyzedFps,
    required this.stagingCopyUs,
    required this.nativeAnalysisUs,
    this.activeDelegate,
    this.effectiveSkipFrames,
  });

  /// Platform id of the analyzed camera stream.
  final String cameraId;

  /// Frames fully analyzed since analysis started.
  final int analyzedFrames;

  /// Frames skipped by the latest-wins gate because the analysis worker
  /// was still busy — the honest "model is slower than the requested
  /// cadence" signal.
  final int droppedFrames;

  /// Analyzed frames per second (EMA).
  final double analyzedFps;

  /// Camera-thread staging-copy cost in microseconds (EMA). Zero on
  /// platforms with a zero-copy handoff (iOS).
  final double stagingCopyUs;

  /// Worker-thread analysis cost — motion + human + object model — in
  /// microseconds (EMA).
  final double nativeAnalysisUs;

  /// Delegate the detector runs on ('nnapi'/'xnnpack'/'cpu'; 'none' when
  /// no model is loaded, null when the platform did not report).
  final String? activeDelegate;

  /// The analysis skip currently in effect: the configured `skipFrames`
  /// when fixed, or the auto-tuned value when `analysisLoadTarget` is
  /// set. Null when the platform did not report it.
  final int? effectiveSkipFrames;

  /// Fraction of gated frames that were dropped (0.0–1.0).
  double get droppedRatio {
    final total = analyzedFrames + droppedFrames;
    return total == 0 ? 0 : droppedFrames / total;
  }

  @override
  List<Object?> get props => [
        cameraId,
        analyzedFrames,
        droppedFrames,
        analyzedFps,
        stagingCopyUs,
        nativeAnalysisUs,
        activeDelegate,
        effectiveSkipFrames,
      ];
}
