import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/detection_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Loads a real model and runs it on camera frames.
///
/// `detection_capability_test.dart` shows that the runtime library is in the
/// build. This one shows that it works: the model loads, XNNPACK accepts it
/// and frames are analyzed. Run it after any change to the runtime version,
/// the C headers or the native binding. It prints the inference time, and the
/// best score per object, so two builds can be compared on the same device.
///
/// The path of the model has an emoji in it, which needs real UTF-8 on the way
/// to the C++ core.
///
/// Run it with `tools/device_tests.sh detection_runtime_test`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a model loads and runs on XNNPACK', (tester) async {
    final media = DuetMedia();
    addTearDown(media.dispose);
    final errors = <String>[];
    final sub = media.errorStream.listen((e) => errors.add('${e.code}'));
    addTearDown(sub.cancel);

    final caps = await media.queryDeviceCapabilities();
    expect(caps.supportsObjectDetection, isTrue);
    final downloaded = await DetectionModel(onStatus: (_) {}).path();
    final model =
        '${File(downloaded).parent.path}/modelo_\u{1F4F7}_\u00f1.tflite';
    File(downloaded).copySync(model);

    await media.initialize(
      mode: SingleCameraMode(cameraId: caps.cameras.first.id),
    );
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(const Duration(seconds: 20));

    for (final delegate in ['xnnpack', 'cpu']) {
      final best = <String, double>{};
      final results = media.analysisStream.listen((r) {
        for (final box in r.detections ?? const <DuetDetectionBox>[]) {
          final score = best[box.object.name] ?? 0;
          if (box.score > score) best[box.object.name] = box.score;
        }
      });
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig(
          modelPath: model,
          skipFrames: 1,
          preferredDelegate: delegate,
          detectionThreshold: 0.3,
          camera: DuetDetectionCamera.both,
        ),
      );
      await Future<void>.delayed(const Duration(seconds: 12));
      final stats = (await media.getPerfStats()).single;
      debugPrint(
        'DETECTION_RUNTIME| asked=$delegate used=${stats.activeDelegate} '
        'analyze_us=${stats.nativeAnalysisUs.toStringAsFixed(0)} '
        'fps=${stats.analyzedFps.toStringAsFixed(1)} '
        'n=${stats.analyzedFrames} best=$best',
      );
      await results.cancel();
      expect(stats.activeDelegate, delegate);
      expect(stats.analyzedFrames, greaterThan(5));
      await media.stopFrameAnalysis();
    }
    expect(errors, isNot(contains(DuetErrorCode.modelLoadFailed)));
  });
}
