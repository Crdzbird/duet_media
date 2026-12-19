import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// `supportsObjectDetection` tells whether the app has the detection runtime,
/// so it has to differ between an app with `duet_media_detection` and one
/// without.
///
/// Expects detection unless it runs with
/// `--dart-define=EXPECT_OBJECT_DETECTION=false`, which is right for an app
/// without the package and for a macOS app that uses CocoaPods. Opens no
/// camera, so it needs no permission and runs in the iOS simulator too.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const expected = bool.fromEnvironment(
    'EXPECT_OBJECT_DETECTION',
    defaultValue: true,
  );

  testWidgets('reports whether the detection runtime is in this build', (
    tester,
  ) async {
    final media = DuetMedia();
    addTearDown(media.dispose);
    final caps = await media.queryDeviceCapabilities();
    expect(caps.supportsObjectDetection, expected);
    if (Platform.isAndroid) expect(caps.cameras, isNotEmpty);
  });
}
