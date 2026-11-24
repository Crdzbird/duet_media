import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/camera_loss_events.dart';
import 'support/fake_host_api.dart';
import 'support/real_media.dart';

/// Runs against the real `MethodChannelDuetMedia`, so the Pigeon decode
/// of the `reason` field and the `cameraAvailable` type is exercised.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DuetMedia media;

  setUp(() => media = realMedia(FakeHostApi()));

  test('an eviction reaches the typed and the error streams', () async {
    final lost = <CameraUnavailable>[];
    final errors = <CaptureError>[];
    final subs = [
      media.cameraUnavailableStream.listen(lost.add),
      media.errorStream.listen(errors.add),
    ];
    addTearDown(() => Future.wait(subs.map((s) => s.cancel())));

    await sendCameraLost('disconnected', '1');
    await pumpEventQueue();

    expect(lost.single.reason, DuetCameraLossReason.disconnected);
    expect(lost.single.cameraId, '1');
    expect(errors.single, same(lost.single));
    expect(errors.single.code, DuetErrorCode.cameraDisconnected);
  });

  test('a free camera reaches the typed and the info streams', () async {
    final available = <CameraAvailable>[];
    final infos = <CaptureInfo>[];
    final subs = [
      media.cameraAvailableStream.listen(available.add),
      media.infoStream.listen(infos.add),
    ];
    addTearDown(() => Future.wait(subs.map((s) => s.cancel())));

    await sendCameraAvailable('1');
    await pumpEventQueue();

    expect(available.single.cameraId, '1');
    expect(infos.single, same(available.single));
  });
}
