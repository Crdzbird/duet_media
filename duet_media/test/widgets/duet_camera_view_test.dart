import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/native_events.dart';
import '../support/two_camera_controller.dart';
import '../support/two_camera_host_api.dart';

void main() {
  Future<DuetCameraPreview> shownPreview(
    WidgetTester tester,
    DuetCameraController controller,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: DuetCameraView(controller: controller)),
    );
    await tester.pump();
    return tester.widget<DuetCameraPreview>(find.byType(DuetCameraPreview));
  }

  testWidgets('shows the placeholder until the controller is initialized', (
    tester,
  ) async {
    final controller = DuetCameraController();
    await tester.pumpWidget(
      MaterialApp(
        home: DuetCameraView(
          controller: controller,
          placeholder: const Text('starting'),
        ),
      ),
    );

    expect(find.text('starting'), findsOneWidget);
    expect(find.byType(DuetCameraPreview), findsNothing);
  });

  testWidgets('derives rotation, mirror and zoom limits from the controller', (
    tester,
  ) async {
    final controller = await previewingController(TwoCameraHostApi());

    final preview = await shownPreview(tester, controller);

    expect(preview.rotationDegrees, 90);
    expect(preview.mirror, isFalse);
    expect(preview.minZoom, 0.5);
    expect(preview.maxZoom, 5);
    expect(preview.controller, controller);
  });

  testWidgets('follows a camera flip and a device rotation', (tester) async {
    final controller = await previewingController(TwoCameraHostApi());
    await shownPreview(tester, controller);

    await controller.flipCamera();
    await sendNativeEvent('onDeviceOrientationChanged', 90);
    final preview = await shownPreview(tester, controller);

    expect(preview.mirror, isTrue);
    expect(preview.rotationDegrees, 0);
  });

  testWidgets('keeps the shape of the picture when the display turns', (
    tester,
  ) async {
    final controller = await previewingController(TwoCameraHostApi());
    double shape() =>
        tester.widget<AspectRatio>(find.byType(AspectRatio)).aspectRatio;

    await shownPreview(tester, controller);
    expect(shape(), closeTo(9 / 16, 0.01));

    await sendNativeEvent('onDeviceOrientationChanged', 90);
    await shownPreview(tester, controller);
    expect(shape(), closeTo(16 / 9, 0.01));
  });
}
