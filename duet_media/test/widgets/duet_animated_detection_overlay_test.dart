import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media/src/widgets/duet_animated_detection_overlay.dart'
    show DuetAnimatedDetectionOverlayState;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

DuetDetectionBox box(
  double x,
  double y, {
  double size = 0.2,
  DuetDetectedObject object = DuetDetectedObject.person,
  double score = 0.9,
}) => DuetDetectionBox(
  object: object,
  score: score,
  xmin: x,
  ymin: y,
  xmax: x + size,
  ymax: y + size,
);

DuetAnalysisResult result(List<DuetDetectionBox> detections) =>
    DuetAnalysisResult(
      motionDetected: true,
      changePercentage: 0.2,
      humanDetected: false,
      humanConfidence: 0,
      detections: detections,
    );

void main() {
  late StreamController<DuetAnalysisResult> source;

  Widget host({Color Function(DuetDetectedObject)? colorFor}) => MaterialApp(
    home: SizedBox(
      width: 400,
      height: 300,
      child: DuetAnimatedDetectionOverlay(
        results: source.stream,
        colorFor: colorFor,
      ),
    ),
  );

  DuetAnimatedDetectionOverlayState state(WidgetTester tester) =>
      tester.state<DuetAnimatedDetectionOverlayState>(
        find.byType(DuetAnimatedDetectionOverlay),
      );

  setUp(() => source = StreamController<DuetAnalysisResult>.broadcast());
  tearDown(() => source.close());

  testWidgets('frames without boxes schedule no work', (tester) async {
    await tester.pumpWidget(host());
    source.add(result([]));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a box that stands still does not keep animating', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    source.add(result([box(0.1, 0.1)]));
    await tester.pumpAndSettle();
    source.add(result([box(0.1, 0.1, score: 0.5)]));
    await tester.pump();
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(state(tester).paintedBoxes().single.score, 0.5);
  });

  testWidgets('a new box fades in at its rect', (tester) async {
    await tester.pumpWidget(host());
    source.add(result([box(0.1, 0.1)]));
    await tester.pump();
    // Probe mid-fade (50/180 ms): visible but far from settled.
    await tester.pump(const Duration(milliseconds: 50));
    var boxes = state(tester).paintedBoxes();
    expect(boxes, hasLength(1));
    expect(boxes.single.opacity, lessThan(0.5));
    expect(boxes.single.rect.left, closeTo(0.1, 1e-9));

    // After the animation settles: fully faded in (times score fade).
    await tester.pumpAndSettle();
    boxes = state(tester).paintedBoxes();
    expect(boxes.single.opacity, closeTo(0.35 + 0.65 * 0.9, 1e-6));
  });

  testWidgets('a moving box interpolates between frames', (tester) async {
    await tester.pumpWidget(host());
    source.add(result([box(0.1, 0.1)]));
    await tester.pump();
    await tester.pumpAndSettle();

    // Same object moved (IoU keeps the id thanks to the tracker).
    source.add(result([box(0.2, 0.1)]));
    // First pump delivers the stream event; second starts the ticker.
    await tester.pump();
    await tester.pump();
    // Halfway through the 180 ms tween.
    await tester.pump(const Duration(milliseconds: 90));
    final mid = state(tester).paintedBoxes().single;
    expect(mid.trackId, 1);
    expect(mid.rect.left, greaterThan(0.11));
    expect(mid.rect.left, lessThan(0.19));

    await tester.pumpAndSettle();
    expect(state(tester).paintedBoxes().single.rect.left, closeTo(0.2, 1e-9));
  });

  testWidgets('an exited track fades out and is removed', (tester) async {
    await tester.pumpWidget(host());
    source.add(result([box(0.1, 0.1)]));
    await tester.pump();
    await tester.pumpAndSettle();

    // Default maxMisses = 3: three empty frames coast, the fourth exits.
    for (var i = 0; i < 4; i++) {
      source.add(result(const []));
      await tester.pump();
    }
    // Exit fade started: still painted, opacity dropping.
    await tester.pump(const Duration(milliseconds: 100));
    final fading = state(tester).paintedBoxes();
    if (fading.isNotEmpty) {
      expect(fading.single.opacity, lessThan(0.6));
    }
    // After the fade completes the track is gone.
    await tester.pumpAndSettle();
    expect(state(tester).paintedBoxes(), isEmpty);
  });

  testWidgets('coasting through a flicker neither fades nor jumps', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    source.add(result([box(0.1, 0.1)]));
    await tester.pump();
    await tester.pumpAndSettle();

    // One missed frame (within maxMisses): box holds steady.
    source.add(result(const []));
    await tester.pump();
    await tester.pumpAndSettle();
    final held = state(tester).paintedBoxes().single;
    expect(held.trackId, 1);
    expect(held.opacity, greaterThan(0.9));

    // Object reappears nearby: same id, glides.
    source.add(result([box(0.12, 0.1)]));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(state(tester).paintedBoxes().single.trackId, 1);
  });

  testWidgets('per-class colors are stable and overridable', (tester) async {
    // Defaults: distinct classes get distinct hues.
    expect(
      DuetAnimatedDetectionOverlay.defaultColorFor(DuetDetectedObject.person),
      isNot(
        DuetAnimatedDetectionOverlay.defaultColorFor(DuetDetectedObject.dog),
      ),
    );

    await tester.pumpWidget(host(colorFor: (_) => const Color(0xFF123456)));
    source.add(result([box(0.1, 0.1)]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(state(tester).paintedBoxes().single.color, const Color(0xFF123456));
    await tester.pumpAndSettle();
  });

  testWidgets('score fade renders low-confidence boxes translucent', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    source.add(result([box(0.1, 0.1, score: 0.4), box(0.6, 0.6, score: 1)]));
    await tester.pump();
    await tester.pumpAndSettle();
    final boxes = state(tester).paintedBoxes();
    final low = boxes.singleWhere((b) => b.score == 0.4);
    final high = boxes.singleWhere((b) => b.score == 1);
    expect(low.opacity, closeTo(0.35 + 0.65 * 0.4, 1e-6));
    expect(high.opacity, closeTo(1, 1e-6));
  });
}
