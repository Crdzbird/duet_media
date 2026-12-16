import 'dart:ui';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lowerHalf = DuetDetectionZone.rect(
    name: 'lower half',
    rect: const Rect.fromLTRB(0, 0.5, 1, 1),
  );

  test('every edge and corner is inside', () {
    const points = [
      Offset(0, 0.5),
      Offset(0.5, 0.5),
      Offset(1, 0.5),
      Offset(1, 0.75),
      Offset(1, 1),
      Offset(0.5, 1),
      Offset(0, 1),
      Offset(0, 0.75),
    ];
    for (final point in points) {
      expect(lowerHalf.contains(point), isTrue, reason: '$point');
    }
  });

  test('a point beyond an edge is outside', () {
    const points = [Offset(0.5, 0.49), Offset(1.01, 1), Offset(0.5, 1.01)];
    for (final point in points) {
      expect(lowerHalf.contains(point), isFalse, reason: '$point');
    }
  });

  test('a box that touches the bottom of the frame is in the zone', () {
    const box = DuetDetectionBox(
      object: DuetDetectedObject.person,
      score: 0.9,
      xmin: 0.4,
      ymin: 0.3,
      xmax: 0.6,
      ymax: 1,
    );
    expect(lowerHalf.containsBox(box), isTrue);
  });
}
