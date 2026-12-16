import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Suspending analysis stops its results, leaves a live stream alone and can be
/// undone, before and after another consumer joins.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('analysis stops and comes back', (tester) async {
    final media = DuetMedia();
    addTearDown(media.dispose);
    var results = 0;
    var frames = 0;
    final analysis = media.analysisStream.listen((_) => results++);
    final stream = media.streamFrameStream.listen((_) => frames++);
    addTearDown(analysis.cancel);
    addTearDown(stream.cancel);

    Future<(int, int)> countFor(int ms) async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      results = 0;
      frames = 0;
      await Future<void>.delayed(Duration(milliseconds: ms));
      return (results, frames);
    }

    final caps = await media.queryDeviceCapabilities();
    await media.initialize(
      mode: SingleCameraMode(cameraId: caps.cameras.first.id),
    );
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(const Duration(seconds: 20));
    await media.startFrameAnalysis(
      const DuetFrameAnalysisConfig(skipFrames: 1),
    );
    expect((await countFor(1500)).$1, greaterThan(3));

    await media.setAnalysisSuspended(suspended: true);
    expect((await countFor(1000)).$1, 0);

    await media.startStreaming(const DuetStreamConfig(fps: 10));
    final streaming = await countFor(1500);
    expect(streaming.$1, 0);
    expect(streaming.$2, greaterThan(3));

    await media.stopStreaming();
    expect(await countFor(1000), (0, 0));

    await media.setAnalysisSuspended(suspended: false);
    expect((await countFor(1500)).$1, greaterThan(3));

    await media.setAnalysisSuspended(suspended: true);
    await media.startFrameAnalysis(
      const DuetFrameAnalysisConfig(skipFrames: 1),
    );
    expect((await countFor(1500)).$1, greaterThan(3));
  });
}
