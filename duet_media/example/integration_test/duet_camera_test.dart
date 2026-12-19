import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// `DuetCamera` on a real camera session: opening, capturing, flipping with a
/// running analysis, and going to another camera screen and back.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> waitFor(WidgetTester tester, bool Function() condition) async {
    final clock = Stopwatch()..start();
    while (!condition() && clock.elapsed < const Duration(seconds: 15)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(condition(), isTrue);
  }

  testWidgets('captures, and keeps analyzing after a flip', (tester) async {
    DuetCameraController? camera;
    final analyzed = <String?>{};
    await tester.pumpWidget(
      MaterialApp(
        home: DuetCamera(
          analysis: const DuetFrameAnalysisConfig(),
          onAnalysis: (result) => analyzed.add(result.cameraId),
          onReady: (opened) => camera = opened,
        ),
      ),
    );
    await waitFor(tester, () => analyzed.isNotEmpty);
    final controller = camera!;

    final photo = await controller.takePicture();
    expect(File(photo).lengthSync(), greaterThan(0));
    final video = await controller.recordFor(const Duration(seconds: 2));
    expect(File(video.filePath).lengthSync(), greaterThan(0));

    await controller.flipCamera();
    final other = controller.value.activeCameraId;
    await waitFor(tester, () => analyzed.contains(other));
  });

  testWidgets('opens again after another camera screen', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    final opened = <DuetCameraController>[];
    DuetCamera camera(DuetLensDirection lens) =>
        DuetCamera(lens: lens, onReady: opened.add);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: camera(DuetLensDirection.back),
      ),
    );
    await waitFor(tester, () => opened.length == 1);

    final page = MaterialPageRoute<void>(
      builder: (_) => camera(DuetLensDirection.front),
    );
    final left = navigator.currentState!.push(page);
    await waitFor(tester, () => opened.length == 2);

    final first = opened.first;
    var closed = false;
    first.addListener(() => closed |= !first.value.isPreviewing);
    navigator.currentState!.pop();
    await left;
    await waitFor(tester, () => closed && first.value.isPreviewing);
    final photo = await first.takePicture();
    expect(File(photo).lengthSync(), greaterThan(0));
  });
}
