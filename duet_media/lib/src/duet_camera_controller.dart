import 'package:duet_media/src/controller/controller_controls.dart';
import 'package:duet_media/src/duet_media.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

export 'controller/duet_camera_value.dart';

/// A [ValueNotifier]-based controller for duet_media, mirroring the
/// official camera plugin's ergonomics: one listenable [value] carries
/// everything a camera UI renders, so widgets rebuild off a single
/// `ValueListenableBuilder` instead of hand-wiring five streams and
/// tracking recording flags themselves.
///
/// ```dart
/// final controller = DuetCameraController();
/// await controller.initialize(
///   mode: SingleCameraMode(cameraId: back.id),
/// );
/// await controller.startPreview();
/// // ...
/// ValueListenableBuilder<DuetCameraValue>(
///   valueListenable: controller,
///   builder: (context, value, _) => value.isRecording
///       ? StopButton(onPressed: controller.stopRecording)
///       : RecordButton(onPressed: controller.startRecording),
/// );
/// ```
///
/// Lifecycle flags come from the NATIVE state stream, so auto-stops
/// (max duration, thermal, detection windows) are reflected without any
/// app-side bookkeeping - the class of bugs the hand-rolled example
/// state suffered from. The raw `DuetMedia` streams stay available via
/// [media] for power users; using both at once is fine.
class DuetCameraController extends ControllerControls {
  /// Creates a controller. Optionally wraps an existing [media] facade
  /// (a fresh one is created otherwise).
  DuetCameraController({DuetMedia? media}) : media = media ?? DuetMedia();

  @override
  final DuetMedia media;
}
