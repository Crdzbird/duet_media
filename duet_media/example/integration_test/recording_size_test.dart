import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// A size that the device cannot record falls back to one it can, and a
/// recording that never started says so at once. Needs a camera and its
/// permission.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<DuetCameraController> open(DuetResolutionPreset preset) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start(resolution: DuetResolutionConfig(preset: preset));
    return controller;
  }

  for (final preset in DuetResolutionPreset.values) {
    testWidgets('a recording starts at ${preset.name}', (_) async {
      final controller = await open(preset);
      final size = controller.value.textureIds!;
      expect(size.primaryWidth, lessThanOrEqualTo(preset.width));
      expect(size.primaryHeight, lessThanOrEqualTo(preset.height));
      final outcome = controller.media.captureEventStream.firstWhere(
        (event) =>
            event is CaptureError ||
            (event is StateChanged && event.stateName == 'recording'),
      );
      await controller.startRecording(audioEnabled: false);
      expect(
        await outcome.timeout(const Duration(seconds: 10)),
        isA<StateChanged>(),
      );
    });
  }

  testWidgets('the largest size gives a file', (_) async {
    final controller = await open(DuetResolutionPreset.uhd2160);
    final video = await controller.recordFor(const Duration(seconds: 2));
    expect(File(video.filePath).lengthSync(), greaterThan(0));
  });

  testWidgets('a stop right after the start does not wait', (_) async {
    final controller = await open(DuetResolutionPreset.hd720);
    await controller.startPreview();
    final clock = Stopwatch()..start();
    await controller.startRecording(audioEnabled: false);
    try {
      await controller.stopRecordingAndAwaitFile();
    } on PlatformException catch (error) {
      expect(error.code, DuetErrorCode.recordingFailed);
    }
    expect(clock.elapsed, lessThan(const Duration(seconds: 6)));
  });
}
