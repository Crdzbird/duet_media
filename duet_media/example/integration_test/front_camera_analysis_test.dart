import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Analysis of a front camera, which used to do nothing by default and to say
/// nothing about it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<DuetMedia> previewOf(DuetCameraDescription camera) async {
    final media = DuetMedia();
    addTearDown(media.dispose);
    await media.initialize(mode: SingleCameraMode(cameraId: camera.id));
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(const Duration(seconds: 20));
    return media;
  }

  Future<DuetCameraDescription?> front() async {
    final caps = await DuetMedia().queryDeviceCapabilities();
    return caps.cameras
        .where((c) => c.lensDirection == DuetLensDirection.front)
        .firstOrNull;
  }

  testWidgets('the default analyzes the active front camera', (tester) async {
    final camera = await front();
    if (camera == null) return markTestSkipped('no front camera');
    final media = await previewOf(camera);
    final first = media.analysisStream.first;
    await media.startFrameAnalysis();
    final result = await first.timeout(const Duration(seconds: 10));
    expect(result.cameraId, camera.id);
  });

  testWidgets('asking for the other camera is reported', (tester) async {
    final camera = await front();
    if (camera == null) return markTestSkipped('no front camera');
    final media = await previewOf(camera);
    final error = media.errorStream.first;
    await media.startFrameAnalysis(
      const DuetFrameAnalysisConfig(camera: DuetDetectionCamera.back),
    );
    final reported = await error.timeout(const Duration(seconds: 10));
    expect(reported.code, DuetErrorCode.analysisCameraUnavailable);
  });
}
