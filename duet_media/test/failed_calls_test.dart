import 'package:duet_media/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show quietly;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/real_media.dart';
import 'support/refusing_host_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DuetCameraController controller;
  late List<String?> codes;

  setUp(() async {
    controller = DuetCameraController(media: realMedia(RefusingHostApi()));
    await controller.initialize(mode: const SingleCameraMode(cameraId: '0'));
    codes = [];
    controller.errorStream.listen((error) => codes.add(error.code));
  });
  tearDown(() => controller.dispose());

  Matcher refuses(String code) => throwsA(
    isA<PlatformException>().having((error) => error.code, 'code', code),
  );

  test('a failed call throws, and also arrives in the stream', () async {
    final before = controller.value.state;
    await expectLater(
      controller.startRecording(),
      refuses('permission_denied'),
    );
    await expectLater(controller.setZoom(2), refuses('unsupported'));
    await pumpEventQueue();
    expect(codes, ['permission_denied', 'unsupported']);
    expect(controller.value.lastError?.code, 'unsupported');
    expect(controller.value.state, before);
  });

  test('a quiet call only throws', () async {
    await expectLater(
      quietly(() => controller.setZoom(2)),
      refuses('unsupported'),
    );
    await pumpEventQueue();
    expect(codes, isEmpty);
    expect(controller.value.lastError, isNull);
  });

  test('a refused start also ends the wait for its file', () async {
    await expectLater(
      controller.startRecording(),
      refuses('permission_denied'),
    );
    await expectLater(
      controller.stopRecordingAndAwaitFile(),
      refuses('permission_denied'),
    );
  });
}
