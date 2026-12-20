import 'package:duet_media_platform_interface/src/channel/channel_platform.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/camera_perf_stats.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/frame_analysis_config.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/stream_config.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// The analysis and streaming calls over the platform channel.
mixin ChannelAnalysis on ChannelPlatform {
  @override
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]) async {
    events.connect();
    events.suspension.configure(config);
    await send(() => hostApi.startFrameAnalysis(config.toApi()));
    await events.suspension.update();
  }

  @override
  Future<void> stopFrameAnalysis() async {
    await send(() => hostApi.stopFrameAnalysis());
    events.suspension.disable();
  }

  @override
  Future<void> setDetectionModel(String modelPath) async {
    await send(() => hostApi.setDetectionModel(modelPath));
  }

  @override
  Future<void> setAnalysisSuspended({required bool suspended}) =>
      hostApi.setAnalysisSuspended(suspended);

  @override
  Future<List<DuetCameraPerfStats>> getPerfStats() async {
    final stats = await hostApi.getPerfStats();
    return [for (final camera in stats) camera.toModel()];
  }

  @override
  Stream<DuetAnalysisResult> get analysisStream {
    events.connect();
    return events.results;
  }

  @override
  Future<void> startStreaming([
    DuetStreamConfig config = const DuetStreamConfig(),
  ]) async {
    events.connect();
    await send(() => hostApi.startStreaming(config.toApi()));
  }

  @override
  Future<void> stopStreaming() => send(() => hostApi.stopStreaming());

  @override
  Stream<DuetStreamFrame> get streamFrameStream {
    events.connect();
    return events.frames;
  }
}
