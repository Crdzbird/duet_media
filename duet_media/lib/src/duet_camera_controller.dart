import 'package:duet_media/src/controller/controller_controls.dart';
import 'package:duet_media/src/duet_media.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

export 'controller/duet_camera_value.dart';

/// Drives a camera and publishes everything a camera screen shows.
///
/// `DuetCamera` creates one for you. Create your own to open the camera
/// yourself, and show it with `DuetCameraView`:
///
/// ```dart
/// final controller = DuetCameraController();
/// await controller.start();
/// final photo = await controller.takePicture();
/// ```
///
/// It is a [ValueNotifier], so a widget that listens to it is always right.
/// The state comes from native code: a recording that stopped by itself, or
/// that a detection started, shows in [value] like any other.
///
/// [media] has the same features without the state, and some rarely needed
/// ones more. Using both at once is fine.
class DuetCameraController extends ControllerControls {
  /// Creates a controller. Optionally wraps an existing [media] facade
  /// (a fresh one is created otherwise).
  DuetCameraController({DuetMedia? media}) : media = media ?? DuetMedia();

  @override
  final DuetMedia media;
}
