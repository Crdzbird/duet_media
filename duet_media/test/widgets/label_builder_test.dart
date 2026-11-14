import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/detections.dart';

void main() {
  test('the default label is the category and a whole percentage', () {
    expect(
      defaultDetectionLabel(DuetDetectedObject.person, 0.874),
      'person 87%',
    );
  });

  testWidgets('both overlays build their chips with labelBuilder', (
    tester,
  ) async {
    final results = StreamController<DuetAnalysisResult>.broadcast();
    addTearDown(results.close);
    final built = <String>[];
    String label(DuetDetectedObject object, double score) {
      built.add(object.name);
      return 'persona';
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            DuetDetectionOverlay(results: results.stream, labelBuilder: label),
            DuetAnimatedDetectionOverlay(
              results: results.stream,
              labelBuilder: label,
            ),
          ],
        ),
      ),
    );
    results.add(detectionResult(const [personBox]));
    await tester.pumpAndSettle();

    expect(built.length, greaterThanOrEqualTo(2));
    expect(built.toSet(), {'person'});
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
