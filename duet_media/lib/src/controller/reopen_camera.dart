import 'package:duet_media/src/duet_camera_controller.dart';

/// Shows the preview of a lost camera again, and tells whether it worked.
///
/// Starting the preview is enough when the session survived, as on Android.
/// Otherwise the session is built again.
Future<bool> reopenCamera(DuetCameraController controller) async =>
    await _succeeds(controller.startPreview) ||
    await _succeeds(() async {
      await controller.reinitialize();
      await controller.startPreview();
    });

Future<bool> _succeeds(Future<void> Function() action) async {
  try {
    await action();
    return true;
  } on Exception {
    return false;
  }
}
