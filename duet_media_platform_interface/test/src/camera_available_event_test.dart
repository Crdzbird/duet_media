import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/capture_events.dart';
import '../support/minimal_host_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<DuetCaptureEvent> events;
  late List<DuetRecordingState> states;

  setUp(() {
    final platform = MethodChannelDuetMedia(hostApi: MinimalHostApi());
    events = [];
    states = [];
    final eventSub = platform.captureEventStream.listen(events.add);
    final stateSub = platform.stateStream.listen(states.add);
    addTearDown(eventSub.cancel);
    addTearDown(stateSub.cancel);
  });

  test('cameraAvailable maps to CameraAvailable, a CaptureInfo', () async {
    await sendCaptureEvent(
      ApiCaptureEvent(
        type: 'cameraAvailable',
        cameraId: '1',
        message: 'Camera 1 is available again',
      ),
    );
    await pumpEventQueue();

    expect(events, const [
      CameraAvailable(message: 'Camera 1 is available again', cameraId: '1'),
    ]);
    expect(events.single, isA<CaptureInfo>());
    expect((events.single as CameraAvailable).cameraId, '1');
    expect(states, isEmpty);
  });

  test('a missing message gets a default one', () async {
    await sendCaptureEvent(
      ApiCaptureEvent(type: 'cameraAvailable', cameraId: '0'),
    );
    await pumpEventQueue();

    expect(
      (events.single as CameraAvailable).message,
      'Camera 0 is available again',
    );
  });

  test('cameraAvailable without a camera id is malformed', () async {
    await sendCaptureEvent(ApiCaptureEvent(type: 'cameraAvailable'));
    await pumpEventQueue();

    expect(
      (events.single as CaptureError).code,
      DuetErrorCode.malformedEvent,
    );
  });
}
