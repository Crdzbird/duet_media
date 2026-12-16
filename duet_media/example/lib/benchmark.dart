import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/benchmark/analysis_scenarios.dart';
import 'package:duet_media_example/benchmark/benchmark_report.dart';
import 'package:duet_media_example/benchmark/benchmark_session.dart';
import 'package:duet_media_example/benchmark/dual_scenarios.dart';
import 'package:duet_media_example/benchmark/recording_scenarios.dart';

/// Runs a fixed list of scenarios and prints the results to the log as
/// `DUET_BENCH|` lines. The files in `baselines/` are written from them.
///
/// It opens and closes sessions on [media] itself, so no other session may
/// be open. The session is closed at the end. Every analysis start resets
/// the counters, so the numbers belong to one scenario each.
Future<void> runBenchmark({
  required DuetMedia media,
  required DuetDeviceCapabilities capabilities,
  required Future<String> Function() modelFile,
  required void Function(String message) onStatus,
}) async {
  onStatus('Benchmark running...');
  final report = BenchmarkReport();
  final session = BenchmarkSession(
    media: media,
    cameras: capabilities,
    report: report,
    model: await _modelPath(modelFile, report),
  );
  try {
    await _runSingle(session);
    await runDualScenarios(session);
  } on Exception catch (error) {
    report.add('ERROR: $error');
  }
  report.printToLog();
  onStatus('Benchmark done, report in logcat');
}

/// Without a model the scenarios that need one are left out.
Future<String?> _modelPath(
  Future<String> Function() modelFile,
  BenchmarkReport report,
) async {
  try {
    return await modelFile();
  } on Exception catch (error) {
    report.add('model_unavailable: $error');
    return null;
  }
}

Future<void> _runSingle(BenchmarkSession session) async {
  final media = session.media;
  final back = session.back;
  final front = session.front;
  final mode = SingleCameraMode(cameraId: back.id);
  await session.timed('init_single_ms', () => media.initialize(mode: mode));
  await session.timed('start_preview_ms', media.startPreview);
  await runAnalysisScenarios(session);
  await runRecordingScenarios(session);
  if (front != null) {
    await session.timed(
      'switch_to_front_ms',
      () => media.switchCamera(front.id),
    );
    await session.timed('switch_to_back_ms', () => media.switchCamera(back.id));
  }
  await media.stopPreview();
  await media.dispose();
}
