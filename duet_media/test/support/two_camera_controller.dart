import 'package:duet_media/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show MethodChannelDuetMedia;

import 'two_camera_host_api.dart';

/// A controller over the real platform implementation talking to [host],
/// initialized on the back camera and previewing.
Future<DuetCameraController> previewingController(
  TwoCameraHostApi host,
) async {
  final controller = DuetCameraController(
    media: DuetMedia(platform: MethodChannelDuetMedia(hostApi: host)),
  );
  await controller.start();
  host.calls.clear();
  return controller;
}
