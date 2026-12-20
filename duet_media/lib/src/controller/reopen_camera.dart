import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show quietly;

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
    await quietly(action);
    return true;
  } on Exception {
    return false;
  }
}
