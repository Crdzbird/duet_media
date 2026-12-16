import 'dart:ui';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media/src/widgets/box_animation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/detections.dart';

void main() {
  const moved = DuetDetectionBox(
    object: DuetDetectedObject.person,
    score: 0.9,
    ymin: 0.1,
    xmin: 0.3,
    ymax: 0.5,
    xmax: 0.7,
  );

  DuetPaintedBox? paint(BoxAnimation box, double t, {double minScore = 0}) =>
      box.paintedAt(
        t,
        trackId: 1,
        minScore: minScore,
        colorFor: (_) => const Color(0xFF000000),
      );

  test('a box below the minimum score is not painted', () {
    final box = BoxAnimation(personBox);
    expect(paint(box, 1, minScore: 0.95), isNull);
    expect(paint(box, 1, minScore: 0.9), isNotNull);
  });

  test('an update in the middle of a run starts where the box is', () {
    final box = BoxAnimation(personBox)
      ..restartFrom(1)
      ..moveTo(moved);
    final halfway = paint(box, 0.5)!.rect;
    box
      ..restartFrom(0.5)
      ..moveTo(personBox);

    expect(halfway.left, closeTo(0.2, 1e-9));
    expect(paint(box, 0)!.rect, halfway);
  });
}
