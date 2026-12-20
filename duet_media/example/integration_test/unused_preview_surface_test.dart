import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Closing a camera whose preview surface was never used. Android below API 29
/// has another kind of preview texture than newer versions, so run this on
/// both. Needs a camera and its permission.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> waitForFrame(DuetCameraController controller) async {
    final frame = controller.media.streamFrameStream.first;
    await controller.startStreaming();
    await frame.timeout(const Duration(seconds: 20));
  }

  Future<SingleCameraMode> anyCamera(DuetCameraController controller) async {
    final device = await controller.queryDeviceCapabilities();
    return SingleCameraMode(cameraId: device.cameras.first.id);
  }

  testWidgets('closes and opens again without a preview', (_) async {
    for (var round = 0; round < 2; round++) {
      final controller = DuetCameraController();
      addTearDown(controller.dispose);
      await controller.start(previewEnabled: false);
      await waitForFrame(controller);
      await controller.dispose();
    }
  });

  testWidgets('closes right after it opened', (_) async {
    for (var round = 0; round < 2; round++) {
      final controller = DuetCameraController();
      addTearDown(controller.dispose);
      await controller.initialize(mode: await anyCamera(controller));
      await controller.dispose();
    }
  });

  testWidgets('initializes twice in a row', (_) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    final mode = await anyCamera(controller);
    await controller.initialize(mode: mode);
    await controller.initialize(mode: mode);
    await controller.startPreview();
    await waitForFrame(controller);
    await controller.dispose();
  });

  for (final mode in const <DuetCameraMode>[
    SingleCameraMode(cameraId: 'missing'),
    DualCameraMode(frontCameraId: 'missing', backCameraId: 'missing'),
  ]) {
    testWidgets('opens after a failed ${mode.runtimeType}', (_) async {
      final controller = DuetCameraController();
      addTearDown(controller.dispose);
      await expectLater(
        controller.initialize(mode: mode),
        throwsA(isA<Exception>()),
      );
      await controller.start();
      await waitForFrame(controller);
      await controller.dispose();
    });
  }
}
