import 'package:duet_media/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show MethodChannelDuetMedia;
import 'package:flutter_test/flutter_test.dart';

import 'support/native_events.dart';
import 'support/two_camera_controller.dart';
import 'support/two_camera_host_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TwoCameraHostApi host;
  late DuetCameraController controller;

  setUp(() async {
    host = TwoCameraHostApi();
    controller = await previewingController(host);
  });

  tearDown(() => controller.dispose());

  test('zoomRange comes from the active camera', () {
    expect(controller.value.zoomRange, (min: 0.5, max: 5.0));
  });

  test('flipCamera switches to the camera facing the other way', () async {
    await controller.flipCamera();
    expect(controller.value.activeCameraId, '1');

    await controller.flipCamera();
    expect(controller.value.activeCameraId, '0');
    expect(host.calls, ['switchCamera 1', 'switchCamera 0']);
  });

  test('flipCamera fails through its future', () async {
    final closed = DuetCameraController(
      media: DuetMedia(platform: MethodChannelDuetMedia(hostApi: host)),
    );
    addTearDown(closed.dispose);
    Object? caught;
    await closed.flipCamera().catchError((Object error) => caught = error);
    expect(caught, isA<StateError>());
  });

  test('keeps the finished recording with its poster', () async {
    await sendVideoFile('/a.mp4', '0');
    expect(controller.value.lastVideoPath, '/a.mp4');
    expect(controller.value.lastVideo?.cameraId, '0');
  });

  test('a camera without a reported range gets a fixed zoom', () async {
    await controller.flipCamera();
    expect(controller.value.zoomRange, (min: 1.0, max: 1.0));
  });

  test(
    'recordingElapsed runs while recording and holds while paused',
    () async {
      const tick = Duration(milliseconds: 30);
      expect(controller.recordingElapsed, Duration.zero);

      await sendState('recording');
      await Future<void>.delayed(tick);
      expect(controller.recordingElapsed, greaterThan(Duration.zero));

      await sendState('paused');
      final held = controller.recordingElapsed;
      await Future<void>.delayed(tick);
      expect(controller.recordingElapsed, held);

      await sendState('previewing');
      await pumpEventQueue();
      expect(controller.recordingElapsed, Duration.zero);
    },
  );

  test('a background recording is remembered until it ends', () async {
    await controller.startRecording(
      background: const DuetBackgroundRecording(notificationTitle: 'Recording'),
    );
    expect(controller.keepsRecordingInBackground, isTrue);

    await sendState('previewing');
    await pumpEventQueue();
    expect(controller.keepsRecordingInBackground, isFalse);
  });
}
