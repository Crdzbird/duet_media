import 'package:duet_media/src/controller/controller_session.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// The short ways to a running preview.
abstract class ControllerStart extends ControllerSession {
  /// Initializes a single-camera session on the first camera facing
  /// [lens], and starts the preview.
  ///
  /// The shortest path from nothing to a live camera - it resolves the
  /// camera id for you, so a caller does not have to query capabilities
  /// and search the list first:
  ///
  /// ```dart
  /// final controller = DuetCameraController();
  /// await controller.start();            // back camera, previewing
  /// ```
  ///
  /// [cameraId] opens one specific camera and wins over [lens]. It is the only
  /// way to reach a device's *second* camera on a given side -
  /// `capabilities.camerasFacing(...)` lists them, and [lens] can only
  /// ever select the first:
  ///
  /// ```dart
  /// final caps = await DuetMedia().queryDeviceCapabilities();
  /// final fronts = caps.camerasFacing(DuetLensDirection.front);
  /// await controller.start(cameraId: fronts.last.id);   // the other one
  /// ```
  ///
  /// With [audioEnabled] false nobody is asked for the microphone, and every
  /// recording is silent.
  ///
  /// Throws [StateError] when the device has no camera facing [lens], or
  /// when [cameraId] is not a camera this device reports. Check
  /// `capabilities.hasFrontCamera` first if a missing front camera is
  /// possible.
  Future<void> start({
    DuetLensDirection lens = DuetLensDirection.back,
    String? cameraId,
    DuetResolutionConfig? resolution,
    bool previewEnabled = true,
    bool audioEnabled = true,
  }) async {
    final capabilities = await media.queryDeviceCapabilities();
    final camera = cameraId != null
        ? capabilities.cameraById(cameraId)
        : capabilities.cameraFacing(lens);
    if (camera == null) {
      throw StateError(
        cameraId != null
            ? 'This device reports no camera with id "$cameraId" '
                  '(available: '
                  '${capabilities.cameras.map((c) => c.id).join(", ")})'
            : 'This device has no ${lens.name}-facing camera',
      );
    }
    await initialize(
      mode: SingleCameraMode(cameraId: camera.id),
      primaryResolution: resolution,
      previewEnabled: previewEnabled,
      audioEnabled: audioEnabled,
    );
    await startPreview();
  }

  /// Initializes a dual-camera session (front + back) and starts the
  /// preview.
  ///
  /// Throws [StateError] when the device cannot run both cameras at
  /// once - check `capabilities.supportsDualCamera` first, since this is
  /// hardware-dependent and common devices lack it.
  Future<void> startDual({
    DuetResolutionConfig? resolution,
    DuetResolutionConfig? secondaryResolution,
    bool audioEnabled = true,
  }) async {
    final capabilities = await media.queryDeviceCapabilities();
    final back = capabilities.backCamera;
    final front = capabilities.frontCamera;
    if (!capabilities.supportsDualCamera || back == null || front == null) {
      throw StateError('This device does not support dual-camera capture');
    }
    await initialize(
      mode: DualCameraMode(frontCameraId: front.id, backCameraId: back.id),
      primaryResolution: resolution,
      secondaryResolution: secondaryResolution,
      audioEnabled: audioEnabled,
    );
    await startPreview();
  }
}
