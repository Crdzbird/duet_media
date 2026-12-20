import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// What an app may do right after it stops a recording. The camera needs a
/// moment to write its last frames then, and the app does not have to know.
/// Needs a camera and its permission.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const clip = Duration(milliseconds: 1500);
  late List<String> errors;

  Future<DuetCameraController> recording() async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    errors = [];
    controller.errorStream.listen((e) => errors.add('${e.code} ${e.message}'));
    await controller.start();
    await controller.startRecording(audioEnabled: false);
    await Future<void>.delayed(clip);
    return controller;
  }

  void expectFile(String path) =>
      expect(File(path).lengthSync(), greaterThan(0));

  testWidgets('a photo', (_) async {
    final controller = await recording();
    final video = controller.videoFileStream.first;
    await controller.stopRecording();
    expectFile(await controller.takePicture());
    expectFile((await video).filePath);
    expect(errors, isEmpty);
  });

  testWidgets('another recording', (_) async {
    final controller = await recording();
    final videos = controller.videoFileStream.take(2).toList();
    await controller.stopRecording();
    await controller.startRecording(audioEnabled: false);
    await Future<void>.delayed(clip);
    await controller.stopRecording();
    for (final video in await videos.timeout(const Duration(seconds: 15))) {
      expectFile(video.filePath);
    }
    expect(errors, isEmpty);
  });

  testWidgets('a flip', (_) async {
    final controller = await recording();
    final video = controller.videoFileStream.first;
    await controller.stopRecording();
    await controller.flipCamera();
    expectFile((await video).filePath);
    expectFile(await controller.takePicture());
    expect(errors, isEmpty);
  });

  testWidgets('no preview', (_) async {
    final controller = await recording();
    final video = controller.videoFileStream.first;
    await controller.stopRecording();
    await controller.stopPreview();
    expectFile((await video).filePath);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(controller.value.state, isA<DuetInitialized>());
    expect(errors, isEmpty);
  });

  testWidgets('nothing more, while it still records', (_) async {
    final controller = await recording();
    await controller.dispose();
    final next = DuetCameraController();
    addTearDown(next.dispose);
    await next.start();
    expectFile(await next.takePicture());
  });
}
