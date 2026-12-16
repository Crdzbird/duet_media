/// Checks that the plugin reports how many cameras can run at once, which is
/// not the number of cameras, and that every reported camera can be opened,
/// including a second one on the same side.
library;

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reports concurrency separately from the camera count', (
    tester,
  ) async {
    final caps = await DuetMedia().queryDeviceCapabilities();

    debugPrint(
      'N4_LIMIT cameras=${caps.cameras.length} '
      'maxConcurrent=${caps.maxConcurrentCameras} '
      'supportsConcurrent=${caps.supportsConcurrentCameras} '
      'supportsDual=${caps.supportsDualCamera} '
      'sets=${caps.concurrentCameraSets}',
    );
    for (final camera in caps.cameras) {
      debugPrint(
        'N4_CAMERA id=${camera.id} facing=${camera.lensDirection.name} '
        'physical=${camera.physicalCameraIds}',
      );
    }

    expect(caps.maxConcurrentCameras, greaterThanOrEqualTo(1));

    expect(
      caps.maxConcurrentCameras,
      lessThanOrEqualTo(caps.cameras.length),
      reason: 'cannot run more cameras at once than the device reports',
    );

    if (caps.supportsDualCamera) {
      expect(caps.supportsConcurrentCameras, isTrue);
      expect(caps.maxConcurrentCameras, greaterThanOrEqualTo(2));
    }

    final ids = caps.cameras.map((c) => c.id).toSet();
    for (final set in caps.concurrentCameraSets) {
      expect(set.length, greaterThanOrEqualTo(2));
      expect(ids.containsAll(set), isTrue, reason: 'unknown id in $set');
      expect(set.length, lessThanOrEqualTo(caps.maxConcurrentCameras));
    }
  });

  testWidgets('every camera is reachable, including a second on a side', (
    tester,
  ) async {
    final media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();

    for (final direction in DuetLensDirection.values) {
      final all = caps.camerasFacing(direction);
      final first = caps.cameraFacing(direction);
      debugPrint(
        'N10_FACING ${direction.name} count=${all.length} '
        'ids=${all.map((c) => c.id).toList()} first=${first?.id}',
      );
      if (all.isEmpty) {
        expect(first, isNull);
      } else {
        expect(first, all.first);
      }
    }

    final byDirection = [
      for (final d in DuetLensDirection.values) ...caps.camerasFacing(d),
    ];
    expect(byDirection.length, caps.cameras.length);

    for (final camera in caps.cameras) {
      final controller = DuetCameraController(media: media);
      try {
        await controller.start(cameraId: camera.id);
        expect(controller.value.activeCameraId, camera.id);
        expect(controller.value.textureIds, isNotNull);
        debugPrint(
          'N10_START id=${camera.id} OK '
          'texture=${controller.value.textureIds!.primary}',
        );
      } finally {
        await controller.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
  });
}
