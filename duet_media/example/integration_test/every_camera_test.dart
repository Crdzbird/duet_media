// Roadmap N1, second half: can the plugin actually drive EVERY camera the
// device reports, one at a time?
//
// Concurrency and reachability are different questions. A device may
// expose three cameras and allow zero concurrent combinations (the
// Galaxy Tab Active5 Pro does), in which case "stream from every camera"
// can only ever mean sequentially — and whether THAT works is worth
// knowing before any N-camera session is designed.
//
//   flutter test integration_test/every_camera_test.dart -d <device>
//
// Opens each reported camera in turn, waits for the previewing state,
// and records the texture it produced.
import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('opens every reported camera in turn', (tester) async {
    final media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();

    // Measurements are printed for the runner, not asserted.
    // ignore: avoid_print
    print(
      'N1_CAMERAS count=${caps.cameras.length} '
      'supportsDual=${caps.supportsDualCamera}',
    );

    final results = <String, String>{};
    for (final camera in caps.cameras) {
      try {
        final ids = await media.initialize(
          mode: SingleCameraMode(cameraId: camera.id),
        );
        await media.startPreview();
        // Give the session a moment to reach previewing on real hardware.
        await Future<void>.delayed(const Duration(seconds: 2));
        results[camera.id] =
            'OK texture=${ids.primary} '
            '${ids.primaryWidth}x${ids.primaryHeight} '
            'facing=${camera.lensDirection.name} '
            'rot=${camera.sensorOrientation} state=${media.state.runtimeType}';
      } on Object catch (e) {
        results[camera.id] = 'FAILED ${e.runtimeType}: $e';
      } finally {
        await media.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }

    for (final entry in results.entries) {
      // Measurements are printed for the runner, not asserted.
      // ignore: avoid_print
      print('N1_CAMERA id=${entry.key} ${entry.value}');
    }

    final failed = results.entries.where((e) => e.value.startsWith('FAILED'));
    expect(
      failed,
      isEmpty,
      reason:
          'every camera the device reports should be openable: '
          '${failed.map((e) => "${e.key} -> ${e.value}").join("; ")}',
    );
  });
}
