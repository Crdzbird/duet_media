import 'dart:ui';

import 'package:duet_media/src/widgets/upright_frame.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const texture = Size(400, 300);

  UprightFrame frame(int turns, {bool mirrored = false}) => UprightFrame(
    textureSize: texture,
    quarterTurns: turns,
    mirrored: mirrored,
  );

  test('a quarter turn swaps the displayed size', () {
    expect(frame(0).displaySize, texture);
    expect(frame(1).displaySize, const Size(300, 400));
  });

  test('a clockwise quarter turn moves top-left to top-right', () {
    expect(frame(1).toDisplay(Offset.zero), const Offset(300, 0));
    expect(frame(1).toDisplay(const Offset(400, 0)), const Offset(300, 400));
  });

  test('mirroring flips the displayed x axis', () {
    final mirrored = frame(0, mirrored: true);
    expect(mirrored.toDisplay(const Offset(100, 50)), const Offset(300, 50));
  });

  test('toTexture inverts toDisplay for every transform', () {
    const point = Offset(120, 70);
    for (final turns in [0, 1, 2, 3, 5]) {
      for (final mirrored in [false, true]) {
        final f = frame(turns, mirrored: mirrored);
        expect(f.toTexture(f.toDisplay(point)), point);
      }
    }
  });

  test('a rect keeps its area and stays inside the display', () {
    const rect = Rect.fromLTWH(40, 30, 100, 60);
    final shown = frame(1, mirrored: true).toDisplayRect(rect);
    expect(shown.size, const Size(60, 100));
    expect(shown.left >= 0 && shown.right <= 300, isTrue);
  });

  /// After alignCanvas, one unit along the canvas x axis must land one
  /// unit to the right on screen, which is what keeps label text upright.
  test('alignCanvas makes the canvas axes read upright on screen', () {
    const origin = Offset(50, 80);
    for (final turns in [0, 1, 2, 3]) {
      for (final mirrored in [false, true]) {
        final f = frame(turns, mirrored: mirrored);
        final canvas = Canvas(PictureRecorder());
        f.alignCanvas(canvas, origin);
        final m = canvas.getTransform();
        Offset shown(double x, double y) => f.toDisplay(
          Offset(m[0] * x + m[4] * y + m[12], m[1] * x + m[5] * y + m[13]),
        );
        expect((shown(0, 0) - origin).distance, closeTo(0, 1e-9));
        expect(
          (shown(10, 0) - origin - const Offset(10, 0)).distance,
          lessThan(1e-9),
        );
        expect(
          (shown(0, 10) - origin - const Offset(0, 10)).distance,
          lessThan(1e-9),
        );
      }
    }
  });
}
