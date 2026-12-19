import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Commands that arrive before the camera is ready wait for it. The app does
/// not have to know how long a camera takes.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  void expectFile(String path) =>
      expect(File(path).lengthSync(), greaterThan(0));

  testWidgets('a photo right after the start', (_) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start();
    expectFile(await controller.takePicture());
  });

  testWidgets('a recording right after the start', (_) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start();
    final video = await controller.recordFor(
      const Duration(milliseconds: 1500),
    );
    expectFile(video.filePath);
  });

  testWidgets('a photo while the analysis and a recording start', (_) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start();
    await controller.takePicture();
    await controller.startFrameAnalysis();
    expectFile(await controller.takePicture());
    await controller.startRecording();
    expectFile(await controller.takePicture());
    await Future<void>.delayed(const Duration(seconds: 1));
    expectFile((await controller.stopRecordingAndAwaitFile()).filePath);
  });

  testWidgets('a photo fails when the camera closes first', (_) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start();
    final photo = expectLater(
      controller.takePicture(),
      throwsA(isA<Exception>()),
    );
    await controller.stopPreview();
    await photo;
  });

  testWidgets('a photo and a recording right after a dual start', (_) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    final device = await controller.queryDeviceCapabilities();
    if (!device.supportsDualCamera) return markTestSkipped('one camera only');
    await controller.startDual();
    for (final camera in [device.backCamera!, device.frontCamera!]) {
      expectFile(await controller.takePicture(cameraId: camera.id));
    }
    await controller.startRecording();
    await Future<void>.delayed(const Duration(seconds: 2));
    final videos = await controller.stopRecordingAndAwaitFiles(count: 2);
    expect(videos, hasLength(2));
  });
}
