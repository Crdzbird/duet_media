import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/camera_device.dart';

void main() {
  late DuetCameraController controller;

  Future<void> show(WidgetTester tester, DuetFrameAnalysisConfig? analysis) =>
      tester.pumpWidget(
        MaterialApp(
          home: DuetCamera(
            analysis: analysis,
            onReady: (opened) => controller = opened,
          ),
        ),
      );

  testWidgets('starts the analysis and draws its boxes', (tester) async {
    final device = CameraDevice.install(CameraDevice());
    await show(tester, const DuetFrameAnalysisConfig());
    await tester.pumpAndSettle();
    expect(device.analyses, hasLength(1));
    expect(find.byType(DuetAnimatedDetectionOverlay), findsOneWidget);
  });

  testWidgets('keeps analyzing after the camera was flipped', (tester) async {
    final device = CameraDevice.install(CameraDevice());
    await show(tester, const DuetFrameAnalysisConfig());
    await tester.pumpAndSettle();

    await controller.flipCamera();
    await tester.pumpAndSettle();
    expect(device.calls, contains('switch to front'));
    expect(device.analyses, hasLength(2));
    expect(controller.value.isAnalyzing, isTrue);
  });

  testWidgets('follows a changed analysis, and stops without one', (
    tester,
  ) async {
    final device = CameraDevice.install(CameraDevice());
    await show(tester, const DuetFrameAnalysisConfig());
    await tester.pumpAndSettle();

    await show(tester, const DuetFrameAnalysisConfig(skipFrames: 9));
    await tester.pumpAndSettle();
    expect(device.analyses.last.skipFrames, 9);

    await show(tester, null);
    await tester.pumpAndSettle();
    expect(device.calls, contains('stopFrameAnalysis'));
    expect(controller.value.isAnalyzing, isFalse);
  });
}
