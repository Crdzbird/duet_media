import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/two_camera_controller.dart';
import 'support/two_camera_host_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TwoCameraHostApi host;
  late DuetCameraController controller;
  late DuetCameraLifecycle lifecycle;

  setUp(() async {
    host = TwoCameraHostApi();
    controller = await previewingController(host);
    lifecycle = DuetCameraLifecycle(controller: controller);
  });

  tearDown(() async {
    lifecycle.dispose();
    await controller.dispose();
  });

  test('hiding stops the preview and resuming restarts it', () async {
    await lifecycle.suspend();
    await lifecycle.resume();

    expect(host.calls, ['stopPreview', 'startPreview']);
  });

  test(
    'resuming does nothing when this helper did not stop anything',
    () async {
      await lifecycle.resume();

      expect(host.calls, isEmpty);
    },
  );

  test('a normal recording is stopped before the preview', () async {
    await controller.startRecording();
    await lifecycle.suspend();

    expect(host.calls, ['startRecording', 'stopRecording', 'stopPreview']);
  });

  test('a background recording is left running', () async {
    await controller.startRecording(
      background: const DuetBackgroundRecording(notificationTitle: 'Recording'),
    );
    await lifecycle.suspend();
    await lifecycle.resume();

    expect(host.calls, ['startRecording']);
  });

  test('attach and dispose are safe to repeat', () {
    lifecycle
      ..attach()
      ..attach();
    expect(lifecycle.isAttached, isTrue);

    lifecycle
      ..dispose()
      ..dispose();
    expect(lifecycle.isAttached, isFalse);
  });
}
