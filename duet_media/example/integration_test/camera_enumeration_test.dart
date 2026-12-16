// Roadmap N4 + N10 on real hardware.
//
// N4: the plugin must report how many cameras can run AT ONCE, separately
// from how many exist. The Galaxy Tab Active5 Pro is the device that
// makes the difference visible — three cameras, no concurrent
// combination at all — so an assertion that the two numbers are simply
// equal would pass on many phones and be wrong here.
//
// N10: every reported camera must be reachable, including a second one
// on the same side, which `frontCamera` alone can never return.
//
//   flutter test integration_test/camera_enumeration_test.dart -d <device>
import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reports concurrency separately from the camera count', (
    tester,
  ) async {
    final caps = await DuetMedia().queryDeviceCapabilities();

    // Measurements are printed for the runner, not asserted.
    // ignore: avoid_print
    print(
      'N4_LIMIT cameras=${caps.cameras.length} '
      'maxConcurrent=${caps.maxConcurrentCameras} '
      'supportsConcurrent=${caps.supportsConcurrentCameras} '
      'supportsDual=${caps.supportsDualCamera} '
      'sets=${caps.concurrentCameraSets}',
    );
    for (final camera in caps.cameras) {
      // Measurements are printed for the runner, not asserted.
      // ignore: avoid_print
      print(
        'N4_CAMERA id=${camera.id} facing=${camera.lensDirection.name} '
        'physical=${camera.physicalCameraIds}',
      );
    }

    // The floor that must hold everywhere: a device with a camera can
    // always run one.
    expect(caps.maxConcurrentCameras, greaterThanOrEqualTo(1));

    // The invariant that actually matters — the limit is a property of
    // the platform, never of the list length.
    expect(
      caps.maxConcurrentCameras,
      lessThanOrEqualTo(caps.cameras.length),
      reason: 'cannot run more cameras at once than the device reports',
    );

    // supportsDualCamera means a front+back PAIR, so it implies (but is
    // not implied by) concurrency.
    if (caps.supportsDualCamera) {
      expect(caps.supportsConcurrentCameras, isTrue);
      expect(caps.maxConcurrentCameras, greaterThanOrEqualTo(2));
    }

    // Every reported set must be a set of ids the device actually
    // reports, and big enough to be worth reporting.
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
      // Measurements are printed for the runner, not asserted.
      // ignore: avoid_print
      print(
        'N10_FACING ${direction.name} count=${all.length} '
        'ids=${all.map((c) => c.id).toList()} first=${first?.id}',
      );
      if (all.isEmpty) {
        expect(first, isNull);
      } else {
        // The shortcut returns exactly the first of the full list — the
        // relationship that makes it safe to keep, and lossy to rely on.
        expect(first, all.first);
      }
    }

    // camerasFacing over every direction must account for every camera:
    // no camera may be invisible to the plural lookup.
    final byDirection = [
      for (final d in DuetLensDirection.values) ...caps.camerasFacing(d),
    ];
    expect(byDirection.length, caps.cameras.length);

    // Open each camera by id through the controller's start(), which is
    // the N10 path an app actually uses for a camera picker.
    for (final camera in caps.cameras) {
      final controller = DuetCameraController(media: media);
      try {
        await controller.start(cameraId: camera.id);
        expect(controller.value.activeCameraId, camera.id);
        expect(controller.value.textureIds, isNotNull);
        // Measurements are printed for the runner, not asserted.
        // ignore: avoid_print
        print(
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
