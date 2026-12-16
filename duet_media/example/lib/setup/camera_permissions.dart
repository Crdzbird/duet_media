import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// Asks for the camera and the microphone, and returns whether both were
/// granted.
///
/// permission_handler does not support macOS. There the system asks on its
/// own when the camera is opened for the first time.
Future<bool> requestCameraPermissions() async {
  if (Platform.isMacOS) return true;
  final camera = await Permission.camera.request();
  final microphone = await Permission.microphone.request();
  return camera.isGranted && microphone.isGranted;
}
