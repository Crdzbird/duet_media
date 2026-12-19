import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media/src/widgets/duet_animated_detection_overlay_state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/detections.dart';

void main() {
  testWidgets('new tracking settings take effect', (tester) async {
    final results = StreamController<DuetAnalysisResult>.broadcast();
    addTearDown(results.close);
    Widget overlay(int maxMisses) => Directionality(
      textDirection: TextDirection.ltr,
      child: DuetAnimatedDetectionOverlay(
        results: results.stream,
        maxMisses: maxMisses,
      ),
    );
    Future<int> boxesAfter(DuetAnalysisResult result) async {
      results.add(result);
      await tester.pumpAndSettle();
      return tester
          .state<DuetAnimatedDetectionOverlayState>(
            find.byType(DuetAnimatedDetectionOverlay),
          )
          .paintedBoxes()
          .length;
    }

    await tester.pumpWidget(overlay(5));
    expect(await boxesAfter(detectionResult([personBox])), 1);
    expect(await boxesAfter(detectionResult([])), 1);

    await tester.pumpWidget(overlay(0));
    expect(await boxesAfter(detectionResult([personBox])), 1);
    expect(await boxesAfter(detectionResult([])), 0);
  });
}
