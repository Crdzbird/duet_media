import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/benchmark/benchmark_session.dart';
import 'package:duet_media_example/benchmark/model_configs.dart';

/// Measures the analysis: without a model, with every configuration of
/// [modelConfigs], and while the camera also streams or records.
Future<void> runAnalysisScenarios(BenchmarkSession session) async {
  await session.analyze(
    'motion_human_skip1',
    const DuetFrameAnalysisConfig(skipFrames: 1, enableHumanDetection: true),
  );
  final model = session.model;
  if (model == null) return;
  for (final MapEntry(key: name, value: config) in modelConfigs(
    model,
  ).entries) {
    await session.analyze(name, config);
  }
  final media = session.media;
  final config = DuetFrameAnalysisConfig(modelPath: model, skipFrames: 1);

  await media.startFrameAnalysis(config);
  await media.startStreaming();
  await session.sample('model_stream_skip1');
  await media.stopStreaming();
  await media.stopFrameAnalysis();

  await media.startFrameAnalysis(config);
  await media.startRecording();
  await session.sample('model_record_skip1');
  await media.stopRecording();
  await media.stopFrameAnalysis();
}
