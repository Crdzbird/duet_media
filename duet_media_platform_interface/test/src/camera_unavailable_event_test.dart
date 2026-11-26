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

  test('an error with a reason maps to CameraUnavailable', () async {
    await sendCaptureEvent(
      ApiCaptureEvent(
        type: 'error',
        code: DuetErrorCode.cameraError,
        message: 'Camera open refused: disabled by policy',
        cameraId: '0',
        reason: 'disabled',
      ),
    );
    await pumpEventQueue();

    expect(events, const [
      CameraUnavailable(
        message: 'Camera open refused: disabled by policy',
        reason: DuetCameraLossReason.disabled,
        code: DuetErrorCode.cameraError,
        cameraId: '0',
      ),
    ]);
    expect(states.last, isA<DuetError>());
  });

  test('CameraUnavailable is still a CaptureError with its code', () async {
    await sendCaptureEvent(
      ApiCaptureEvent(
        type: 'error',
        code: DuetErrorCode.cameraDisconnected,
        message: 'Camera disconnected',
        cameraId: '1',
        reason: 'disconnected',
      ),
    );
    await pumpEventQueue();

    final error = events.single as CaptureError;
    expect(error.code, DuetErrorCode.cameraDisconnected);
    final lost = error as CameraUnavailable;
    expect(lost.reason, DuetCameraLossReason.disconnected);
    expect(lost.reason.isContention, isTrue);
  });

  test('an unknown reason maps to unknown instead of failing', () async {
    await sendCaptureEvent(
      ApiCaptureEvent(type: 'error', message: 'x', reason: 'brandNew'),
    );
    await pumpEventQueue();

    expect(
      (events.single as CameraUnavailable).reason,
      DuetCameraLossReason.unknown,
    );
  });

  test('an error without a reason stays a plain CaptureError', () async {
    await sendCaptureEvent(
      ApiCaptureEvent(type: 'error', message: 'boom', code: 'session_error'),
    );
    await pumpEventQueue();

    expect(events.single, isNot(isA<CameraUnavailable>()));
    expect(
      events.single,
      const CaptureError(message: 'boom', code: 'session_error'),
    );
  });
}
