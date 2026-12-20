import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// A camera opened without sound records none, whatever the app asks for, and
/// one with sound is not affected by it. Needs a camera and its permission.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const clip = Duration(seconds: 2);

  testWidgets('a camera without sound makes silent videos', (_) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start(audioEnabled: false);
    expect((await controller.recordFor(clip)).hasAudio, isFalse);

    await controller.reinitialize();
    await controller.startPreview();
    expect((await controller.recordFor(clip)).hasAudio, isFalse);
  });

  testWidgets('the next camera has sound again', (_) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start();
    expect((await controller.recordFor(clip)).hasAudio, isTrue);
  });
}
