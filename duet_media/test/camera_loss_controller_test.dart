import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/camera_loss_events.dart';
import 'support/fake_host_api.dart';
import 'support/real_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DuetCameraController controller;

  setUp(() async {
    controller = DuetCameraController(media: realMedia(FakeHostApi()));
    await controller.initialize(mode: const SingleCameraMode(cameraId: '1'));
  });

  tearDown(() => controller.dispose());

  test('the controller keeps the typed loss and the return', () async {
    await sendCameraLost('disabled', '1');
    await pumpEventQueue();

    final lastError = controller.value.lastError;
    expect(lastError, isA<CameraUnavailable>());
    expect(
      (lastError! as CameraUnavailable).reason,
      DuetCameraLossReason.disabled,
    );
    expect(controller.value.state, isA<DuetError>());

    await sendCameraAvailable('1');
    await pumpEventQueue();

    expect(
      controller.value.lastInfo,
      const CameraAvailable(
        message: 'Camera 1 is available again',
        cameraId: '1',
      ),
    );
  });

  test('a consumer can reopen once the camera is free again', () async {
    final reopened = Completer<void>();
    final sub = controller.media.cameraAvailableStream.listen((_) async {
      await controller.startPreview();
      reopened.complete();
    });
    addTearDown(sub.cancel);

    await sendCameraLost('inUse', '1');
    await sendCameraAvailable('1');
    await reopened.future;
    await pumpEventQueue();

    expect(controller.value.state, isA<DuetPreviewing>());
  });

  test('recovery still treats a typed loss as recoverable', () async {
    var recovered = 0;
    final recovery = DuetCameraRecovery(
      controller: controller,
      backoff: Duration.zero,
      onRecovered: () => recovered++,
    )..start();
    addTearDown(recovery.dispose);

    await sendCameraLost('disconnected', '1');
    await pumpEventQueue();

    expect(recovered, 1);
  });
}
