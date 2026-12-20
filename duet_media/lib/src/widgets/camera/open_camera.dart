import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/widgets/camera/duet_camera.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Opens what [camera] asks for, or the closest that the device has.
Future<void> openCamera(
  DuetCameraController controller,
  DuetCamera camera,
) async {
  final device = await controller.queryDeviceCapabilities();
  final resolution = camera.resolution;
  if (camera.dual && device.supportsDualCamera) {
    final shared =
        resolution ??
        const DuetResolutionConfig(preset: DuetResolutionPreset.hd720);
    return await controller.startDual(
      resolution: shared,
      secondaryResolution: shared,
      audioEnabled: camera.audioEnabled,
    );
  }
  final found = device.cameraFacing(camera.lens) ?? device.cameras.firstOrNull;
  if (found == null) throw StateError('This device has no camera');
  await controller.start(
    cameraId: found.id,
    resolution: resolution,
    audioEnabled: camera.audioEnabled,
  );
}
