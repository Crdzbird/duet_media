import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// What the plugin does on a device without a camera, such as the iOS
/// simulator: it loads, answers every call and never hangs or crashes.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every call is answered without a camera', (tester) async {
    final media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();
    if (caps.cameras.isNotEmpty) return markTestSkipped('has a camera');
    expect(caps.supportsDualCamera, isFalse);

    Future<String> outcome(Future<void> Function() call) async {
      try {
        await call().timeout(const Duration(seconds: 15));
        return 'answered';
      } on Exception catch (error) {
        return error.runtimeType.toString();
      }
    }

    final calls = {
      'initialize': () =>
          media.initialize(mode: const SingleCameraMode(cameraId: 'back')),
      'startPreview': media.startPreview,
      'startFrameAnalysis': media.startFrameAnalysis,
      'takePicture': media.takePicture,
      'startRecording': media.startRecording,
      'stopRecording': media.stopRecording,
      'stopFrameAnalysis': media.stopFrameAnalysis,
      'stopPreview': media.stopPreview,
      'dispose': media.dispose,
    };
    for (final call in calls.entries) {
      final result = await outcome(call.value);
      debugPrint('NO_CAMERA|${call.key}: $result');
      expect(result, isNot('TimeoutException'), reason: call.key);
    }
  });
}
