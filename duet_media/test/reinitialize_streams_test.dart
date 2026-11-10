import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_host_api.dart';
import 'support/native_events.dart';
import 'support/real_media.dart';

/// These run against the real `MethodChannelDuetMedia`, because the
/// defect they guard (streams closed by dispose) cannot occur with a mock
/// platform whose streams outlive it.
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

  test('state keeps tracking the platform after reinitialize', () async {
    await controller.reinitialize();
    await controller.startPreview();
    await pumpEventQueue();

    expect(controller.value.state, isA<DuetPreviewing>());
  });

  test('capture events still arrive after reinitialize', () async {
    await controller.reinitialize();
    await sendVideoFile('/clip.mp4', '0');
    await pumpEventQueue();

    expect(controller.value.lastVideoPath, '/clip.mp4');
  });

  test('reinitialize resets every tracked control', () async {
    await controller.setZoom(3);
    await controller.reinitialize();

    expect(controller.value.zoom, 1);
    expect(controller.value.torchEnabled, isFalse);
  });

  test('recovery reacts again after a hard recovery', () async {
    var recovered = 0;
    final recovery = DuetCameraRecovery(
      controller: controller,
      backoff: Duration.zero,
      onRecovered: () => recovered++,
    )..start();
    addTearDown(recovery.dispose);

    host.failingPreviewStarts = 1;
    await sendCaptureError(DuetErrorCode.cameraError);
    await pumpEventQueue();
    expect(recovered, 1);

    await sendCaptureError(DuetErrorCode.cameraError);
    await pumpEventQueue();
    expect(recovered, 2);
  });
}
