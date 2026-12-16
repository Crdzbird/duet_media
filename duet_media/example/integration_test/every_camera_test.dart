/// Opens every camera of the device, one after the other, and waits for the
/// preview of each.
library;

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('opens every reported camera in turn', (tester) async {
    final media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();

    debugPrint(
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
      debugPrint('N1_CAMERA id=${entry.key} ${entry.value}');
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
