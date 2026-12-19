import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/benchmark/benchmark_report.dart';
import 'package:duet_media_example/benchmark/cpu_clock.dart';

/// What every scenario needs: the plugin, the cameras, the model, and the
/// ways to measure.
final class BenchmarkSession {
  const factory BenchmarkSession({
    required DuetMedia media,
    required DuetDeviceCapabilities cameras,
    required BenchmarkReport report,
    required String? model,
  }) = BenchmarkSession._;

  const BenchmarkSession._({
    required this.media,
    required this.cameras,
    required this.report,
    required this.model,
  });

  final DuetMedia media;
  final DuetDeviceCapabilities cameras;
  final BenchmarkReport report;

  /// Path of the detection model, or null when there is none.
  final String? model;

  DuetCameraDescription get back => cameras.backCamera ?? cameras.cameras.first;

  DuetCameraDescription? get front => cameras.frontCamera;

  /// Runs [action] and reports how many milliseconds it took.
  Future<void> timed(String name, Future<void> Function() action) async {
    final start = DateTime.now();
    await action();
    final elapsed = DateTime.now().difference(start).inMilliseconds;
    report.add('$name=$elapsed');
  }

  /// Analyzes with [config] for ten seconds and reports the processor use
  /// and the counters of each camera.
  Future<void> analyze(String name, DuetFrameAnalysisConfig config) async {
    await media.startFrameAnalysis(config);
    await sample(name);
    await media.stopFrameAnalysis();
  }

  /// Measures for ten seconds whatever is running now.
  Future<void> sample(String name) async {
    final cpuBefore = cpuSeconds();
    final start = DateTime.now();
    await Future<void>.delayed(const Duration(seconds: 10));
    final cpuAfter = cpuSeconds();
    final wall = DateTime.now().difference(start).inMilliseconds / 1000.0;
    final cores = cpuBefore != null && cpuAfter != null && wall > 0
        ? ((cpuAfter - cpuBefore) / wall).toStringAsFixed(2)
        : '-';
    report.add('$name cpu_cores=$cores');
    for (final stats in await media.getPerfStats()) {
      report.add('$name ${_describe(stats)}');
    }
  }

  String _describe(DuetCameraPerfStats stats) =>
      'cam=${stats.cameraId} '
      'fps=${stats.analyzedFps.toStringAsFixed(1)} '
      'drop=${(stats.droppedRatio * 100).toStringAsFixed(1)}% '
      'copy=${stats.stagingCopyUs.toStringAsFixed(0)}us '
      'analyze=${stats.nativeAnalysisUs.toStringAsFixed(0)}us '
      'n=${stats.analyzedFrames} dg=${stats.activeDelegate ?? '-'} '
      'skip=${stats.effectiveSkipFrames ?? '-'}';
}
