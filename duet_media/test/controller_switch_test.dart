import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_host_api.dart';
import 'support/real_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeHostApi host;
  late DuetCameraController controller;

  setUp(() async {
    host = FakeHostApi();
    controller = DuetCameraController(
      media: realMedia(host),
    );
    await controller.initialize(mode: const SingleCameraMode(cameraId: '0'));
  });

  tearDown(() => controller.dispose());

  test('a switch resets the per-camera controls', () async {
    await controller.setZoom(3);

    await controller.switchCamera('1');

    expect(controller.value.activeCameraId, '1');
    expect(controller.value.zoom, 1);
  });

  test('a second switch waits for the first to settle', () async {
    host.gate = Completer<void>();
    final first = controller.switchCamera('1');
    final second = controller.switchCamera('0');
    await pumpEventQueue();
    expect(host.switchCalls, ['1']);

    host.gate!.complete();
    await Future.wait([first, second]);

    expect(host.switchCalls, ['1', '0']);
    expect(controller.value.activeCameraId, '0');
  });
}
