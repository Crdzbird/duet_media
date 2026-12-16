import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/benchmark/benchmark_session.dart';
import 'package:duet_media_example/benchmark/record_clip.dart';

/// Analyzes both cameras at once, then records both into one
/// picture-in-picture file. Skipped without dual support or a model.
Future<void> runDualScenarios(BenchmarkSession session) async {
  final front = session.front;
  final model = session.model;
  final supportsDual = session.cameras.supportsDualCamera;
  if (!supportsDual || front == null || model == null) return;
  final media = session.media;
  const hd720 = DuetResolutionConfig(preset: DuetResolutionPreset.hd720);
  await session.timed(
    'init_dual_ms',
    () => media.initialize(
      mode: DualCameraMode(
        frontCameraId: front.id,
        backCameraId: session.back.id,
      ),
      primaryResolution: hd720,
      secondaryResolution: hd720,
    ),
  );
  await media.startPreview();
  await session.analyze(
    'dual_model_both_skip1',
    DuetFrameAnalysisConfig(
      modelPath: model,
      skipFrames: 1,
      camera: DuetDetectionCamera.both,
    ),
  );
  await recordClip(
    session,
    name: 'rec_composite_pip',
    length: const Duration(seconds: 6),
    start: () => media.startRecording(
      videoBitrate: 6000000,
      audioEnabled: false,
      composite: const DuetCompositeConfig(),
    ),
  );
  await media.stopPreview();
  await media.dispose();
}
