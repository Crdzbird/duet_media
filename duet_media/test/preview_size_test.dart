import 'package:duet_media/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show ApiCaptureEvent;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/dual_host_api.dart';
import 'support/fake_host_api.dart';
import 'support/native_events.dart';
import 'support/real_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DuetCameraController controller;

  setUp(
    () => controller = DuetCameraController(media: realMedia(FakeHostApi())),
  );
  tearDown(() => controller.dispose());

  Future<void> sendSize(String? size, String cameraId) => sendNativeEvent(
    'onCaptureEvent',
    ApiCaptureEvent(type: 'previewSize', message: size, cameraId: cameraId),
  );

  List<int> sizes() {
    final ids = controller.value.textureIds!;
    return [
      ids.primaryWidth,
      ids.primaryHeight,
      ids.secondaryWidth,
      ids.secondaryHeight,
    ];
  }

  test('a flip to a smaller camera changes the primary texture', () async {
    await controller.initialize(mode: const SingleCameraMode(cameraId: '0'));
    await sendSize('640x480', '1');
    expect(sizes(), [640, 480, 1920, 1080]);
    expect(controller.value.lastInfo?.previewSize, (width: 640, height: 480));
  });

  test('each camera of a dual session has its own size', () async {
    controller = DuetCameraController(media: realMedia(DualHostApi()));
    await controller.initialize(
      mode: const DualCameraMode(frontCameraId: '1', backCameraId: '0'),
    );
    await sendSize('640x480', '1');
    expect(sizes(), [1920, 1080, 640, 480]);
    await sendSize('1280x720', '0');
    expect(sizes(), [1280, 720, 640, 480]);
  });

  test('a size that cannot be read changes nothing', () async {
    await controller.initialize(mode: const SingleCameraMode(cameraId: '0'));
    for (final size in [null, '', '640', '640x', '1x2x3']) {
      await sendSize(size, '1');
      expect(controller.value.lastError?.code, DuetErrorCode.malformedEvent);
    }
    expect(sizes(), [1920, 1080, 1920, 1080]);
  });

  testWidgets('the preview takes the new shape', (tester) async {
    await controller.initialize(mode: const SingleCameraMode(cameraId: '0'));
    await tester.pumpWidget(
      MaterialApp(
        home: Center(child: DuetCameraView(controller: controller)),
      ),
    );
    double shape() {
      final size = tester.getSize(find.byType(Texture));
      return size.width / size.height;
    }

    expect(shape(), closeTo(16 / 9, 0.01));
    await sendSize('640x480', '1');
    await tester.pump();
    expect(shape(), closeTo(4 / 3, 0.01));
  });
}
