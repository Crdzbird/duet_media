// Capability reporting for the detection runtime (roadmap D6).
//
// The whole point of `supportsObjectDetection` is that it tells the truth
// about the BUILD, so an app can hide model-backed features instead of
// discovering the state from a failed model load. A flag that is merely
// present proves nothing — it has to disagree between the two builds.
//
// So this test is run twice against the same device, once per
// configuration, and told which answer to expect:
//
//   flutter test integration_test/detection_capability_test.dart \
//     --dart-define=EXPECT_OBJECT_DETECTION=true    # with the package
//   flutter test integration_test/detection_capability_test.dart \
//     --dart-define=EXPECT_OBJECT_DETECTION=false   # without it
//
// It needs no camera permission (Android reports characteristics without
// one) and never opens a session, so it is safe to run on a locked device
// — unlike the hardware smoke.
import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const expected = bool.fromEnvironment('EXPECT_OBJECT_DETECTION');

  testWidgets('reports whether the detection runtime is in this build', (
    tester,
  ) async {
    final media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();

    // The runner script greps this line, and a failed expect() below is
    // easier to read next to the value that produced it.
    // ignore: avoid_print
    print(
      'supportsObjectDetection=${caps.supportsObjectDetection} '
      'expected=$expected',
    );

    expect(
      caps.supportsObjectDetection,
      expected,
      reason: expected
          ? 'this build depends on duet_media_detection, so the TFLite '
                'runtime should be packaged and resolvable'
          : 'this build omits duet_media_detection, so there is no '
                'libLiteRt.so for the native layer to dlopen',
    );

    // The camera half must be unaffected either way — that is the promise
    // that makes the detection-free build worth shipping.
    expect(caps.cameras, isNotEmpty);
  });
}
