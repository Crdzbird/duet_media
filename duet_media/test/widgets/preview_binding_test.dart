import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_host_api.dart';
import '../support/real_media.dart';

void main() {
  const ids = DuetTextureIds(primary: 1);
  late FakeHostApi host;
  late DuetCameraController controller;

  setUp(() {
    host = FakeHostApi();
    controller = DuetCameraController(media: realMedia(host));
  });

  Future<void> show(WidgetTester tester, DuetCameraPreview preview) =>
      tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(width: 400, height: 300, child: preview),
          ),
        ),
      );

  /// Moves two fingers from [from] to [to] pixels either side of center.
  Future<void> pinch(WidgetTester tester, double from, double to) async {
    final center = tester.getCenter(find.byType(DuetCameraPreview));
    final left = await tester.createGesture();
    final right = await tester.createGesture();
    await left.down(center - Offset(from, 0));
    await right.down(center + Offset(from, 0));
    await tester.pump(const Duration(milliseconds: 16));
    for (var step = 1; step <= 5; step++) {
      final spread = from + (to - from) * step / 5;
      await left.moveTo(center - Offset(spread, 0));
      await right.moveTo(center + Offset(spread, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
  }

  testWidgets('publishes its transform to the overlay', (tester) async {
    DuetPreviewOrientation? seen;
    final overlay = Builder(
      builder: (context) {
        seen = DuetPreviewOrientation.maybeOf(context);
        return const SizedBox.expand();
      },
    );
    await show(
      tester,
      DuetCameraPreview(
        media: controller.media,
        textureIds: ids,
        rotationDegrees: 90,
        mirror: true,
        overlay: overlay,
      ),
    );

    expect(seen?.quarterTurns, 1);
    expect(seen?.mirrored, isTrue);
  });

  testWidgets('a pinch-in goes below 1.0 when minZoom allows', (tester) async {
    await show(
      tester,
      DuetCameraPreview(media: controller.media, textureIds: ids, minZoom: 0.5),
    );

    await pinch(tester, 80, 20);

    expect(host.zoomCalls.last, closeTo(0.5, 0.01));
  });

  testWidgets('a bound controller tracks the pinch and seeds the next one', (
    tester,
  ) async {
    await controller.setZoom(2);
    await show(
      tester,
      DuetCameraPreview(
        media: controller.media,
        controller: controller,
        textureIds: ids,
      ),
    );

    await pinch(tester, 20, 40);

    expect(controller.value.zoom, greaterThan(2));
    expect(controller.value.zoom, host.zoomCalls.last);
  });
}
