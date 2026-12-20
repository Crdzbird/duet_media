import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/camera_device.dart';
import 'support/settle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// All tests can run in one process, and an earlier one may have left its
  /// controller open. Opening and closing one here gives the camera back.
  setUp(() async {
    CameraDevice.install(CameraDevice());
    final controller = DuetCameraController();
    await controller.start();
    await controller.dispose();
  });

  test('a closed screen leaves the camera of the next one open', () async {
    final device = CameraDevice.install(CameraDevice());
    final first = DuetCameraController();
    final second = DuetCameraController();
    await first.start();
    await second.start(lens: DuetLensDirection.front);

    await first.dispose();
    expect(device.isOpen, isTrue);

    await second.dispose();
    expect(device.isOpen, isFalse);
  });

  test('a controller that never opened leaves the camera alone', () async {
    final device = CameraDevice.install(CameraDevice());
    final open = DuetCameraController();
    await open.start();

    await DuetCameraController().dispose();
    expect(device.isOpen, isTrue);
    await open.dispose();
    expect(device.isOpen, isFalse);

    final calls = device.calls.length;
    await DuetCameraController().dispose();
    expect(device.calls, hasLength(calls));
  });

  test('a session opened through media closes with its controller', () async {
    final device = CameraDevice.install(CameraDevice());
    final controller = DuetCameraController();
    await controller.media.initialize(
      mode: const SingleCameraMode(cameraId: 'back'),
    );
    expect(device.isOpen, isTrue);
    await controller.dispose();
    expect(device.isOpen, isFalse);
  });

  test('a camera that opens too late is closed again', () async {
    final device = CameraDevice.install(CameraDevice());
    final controller = DuetCameraController();
    final started = expectLater(controller.start(), throwsStateError);
    await controller.dispose();
    await started;
    expect(device.isOpen, isFalse);
  });

  testWidgets('a camera screen opens again when it is back on top', (
    tester,
  ) async {
    final device = CameraDevice.install(CameraDevice());
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const DuetCamera()),
    );
    await tester.pumpAndSettle();

    final left = navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const DuetCamera(lens: DuetLensDirection.front),
      ),
    );
    await tester.pumpAndSettle();
    expect(device.calls.where((call) => call.startsWith('open')), [
      'open back',
      'open front',
    ]);

    navigator.currentState!.pop();
    await left;
    await settle(tester);
    expect(device.calls.last, 'startPreview');
    expect(device.calls.where((call) => call.startsWith('open')), [
      'open back',
      'open front',
      'open back',
    ]);
    expect(device.isOpen, isTrue);
  });
}
