import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media/src/widgets/duet_animated_detection_overlay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/detections.dart';

void main() {
  Widget app(Widget overlay) => MaterialApp(home: overlay);

  /// Lets the fade-in finish, then counts the boxes that would paint.
  Future<int> painted(WidgetTester tester) async {
    await tester.pumpAndSettle();
    return tester
        .state<DuetAnimatedDetectionOverlayState>(
          find.byType(DuetAnimatedDetectionOverlay),
        )
        .paintedBoxes()
        .length;
  }

  testWidgets('the animated overlay follows a replaced stream', (tester) async {
    final first = StreamController<DuetAnalysisResult>.broadcast();
    final second = StreamController<DuetAnalysisResult>.broadcast();
    addTearDown(first.close);
    addTearDown(second.close);

    await tester.pumpWidget(
      app(DuetAnimatedDetectionOverlay(results: first.stream)),
    );
    await tester.pumpWidget(
      app(DuetAnimatedDetectionOverlay(results: second.stream)),
    );
    second.add(detectionResult(const [personBox]));

    expect(await painted(tester), 1);
    expect(first.hasListener, isFalse);
  });

  testWidgets('cameraId selects one camera', (tester) async {
    final results = StreamController<DuetAnalysisResult>.broadcast();
    addTearDown(results.close);
    await tester.pumpWidget(
      app(
        DuetAnimatedDetectionOverlay(results: results.stream, cameraId: 'back'),
      ),
    );

    results.add(detectionResult(const [personBox], cameraId: 'front'));
    expect(await painted(tester), 0);

    results.add(detectionResult(const [personBox], cameraId: 'back'));
    expect(await painted(tester), 1);
  });
}
