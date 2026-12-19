/// Checks on a real camera stream that `motionThreshold` reaches the native
/// motion detector: for every analyzed frame, the reported motion flag must
/// equal `changePercentage > motionThreshold` for the threshold the caller
/// set, not for the 0.05 default.
///
/// It needs a camera that sees change. On an Android emulator that is the front
/// camera, the back one shows a room where nothing moves:
///
/// ```sh
/// tools/device_tests.sh -x "--dart-define=LENS=front" motion_threshold
/// ```
library;

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _lens = String.fromEnvironment('LENS', defaultValue: 'back');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the motion flag follows the configured threshold', (
    tester,
  ) async {
    final media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();
    expect(caps.cameras, isNotEmpty, reason: 'needs a camera');
    final camera =
        caps.cameraFacing(DuetLensDirection.values.byName(_lens)) ??
        caps.cameras.first;

    await media.initialize(mode: SingleCameraMode(cameraId: camera.id));
    addTearDown(media.dispose);
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(const Duration(seconds: 15));

    Future<List<DuetAnalysisResult>> sample(double threshold) async {
      final results = <DuetAnalysisResult>[];
      final sub = media.analysisStream.listen(results.add);
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig.forProfile(
          DuetPowerProfile.performance,
          motionThreshold: threshold,
        ),
      );
      await Future<void>.delayed(const Duration(seconds: 4));
      await media.stopFrameAnalysis();
      await sub.cancel();
      return results;
    }

    for (final threshold in [0.0, 0.02, 1.0]) {
      final results = await sample(threshold);
      final changes = results.map((r) => r.changePercentage).toList();
      final maxChange = changes.fold<double>(0, (a, b) => a > b ? a : b);
      final flagged = results.where((r) => r.motionDetected).length;
      debugPrint(
        'threshold=$threshold frames=${results.length} '
        'flagged=$flagged maxChange=${maxChange.toStringAsFixed(4)}',
      );
      expect(results.length, greaterThan(5), reason: 'too few frames');
      expect(
        maxChange,
        greaterThan(0.05),
        reason: 'the scene must change by more than the 0.05 default',
      );
      for (final r in results) {
        expect(
          r.motionDetected,
          r.changePercentage > threshold,
          reason: 'change ${r.changePercentage} at threshold $threshold',
        );
      }
    }
  });
}
