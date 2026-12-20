import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/camera_device.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CameraDevice device;

  setUp(() => device = CameraDevice.install(CameraDevice()));

  test('a camera has sound unless the app says no', () async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start();
    expect(device.audioEnabled, isTrue);
    await controller.start(audioEnabled: false);
    expect(device.audioEnabled, isFalse);
  });

  test('a camera that opens again keeps the setting', () async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start(audioEnabled: false);
    device.audioEnabled = null;
    await controller.reinitialize();
    expect(device.audioEnabled, isFalse);
  });

  testWidgets('the widget passes it on', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DuetCamera(audioEnabled: false)),
    );
    await tester.pumpAndSettle();
    expect(device.isOpen, isTrue);
    expect(device.audioEnabled, isFalse);
  });
}
