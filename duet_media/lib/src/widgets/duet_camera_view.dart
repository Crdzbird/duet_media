import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/extensions/duet_camera_orientation.dart';
import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetCameraDescription;
import 'package:flutter/widgets.dart';

/// A [DuetCameraPreview] that configures itself from a
/// [DuetCameraController].
///
/// `DuetCameraPreview` takes its rotation, mirroring, zoom limits and
/// camera id as parameters, and every app derives them the same way. This
/// widget does that derivation and rebuilds when the controller changes:
///
/// - rotation follows the device rotation and the camera's sensor
///   orientation;
/// - front cameras are mirrored;
/// - pinch zoom is limited to the camera's reported range, and zoom and
///   the AE/AF lock go through the controller;
/// - a camera switch updates all of the above.
///
/// ```dart
/// DuetCameraView(
///   controller: controller,
///   overlay: DuetDetectionOverlay(results: controller.media.analysisStream),
/// )
/// ```
///
/// In a dual session, [camera] selects which of the two to show.
final class DuetCameraView extends StatelessWidget {
  /// Creates a preview driven by [controller].
  const factory DuetCameraView({
    required DuetCameraController controller,
    DuetPreviewCamera camera,
    Widget? overlay,
    Widget placeholder,
    Key? key,
  }) = DuetCameraView._;

  const DuetCameraView._({
    required this.controller,
    this.camera = DuetPreviewCamera.primary,
    this.overlay,
    this.placeholder = const SizedBox.shrink(),
    super.key,
  });

  /// The controller that owns the session.
  final DuetCameraController controller;

  /// Which camera of the session to show.
  final DuetPreviewCamera camera;

  /// Stacked over the preview; see [DuetCameraPreview.overlay].
  final Widget? overlay;

  /// Shown until the controller is initialized.
  final Widget placeholder;

  bool get _isSecondary => camera == DuetPreviewCamera.secondary;

  DuetCameraDescription? _description(DuetCameraValue value) =>
      _isSecondary ? value.capabilities?.frontCamera : value.activeCamera;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) {
      final ids = value.textureIds;
      if (ids == null) return placeholder;
      final description = _description(value);
      final reportedMin = description?.minZoom ?? 1.0;
      final minZoom = reportedMin > 0 ? reportedMin : 1.0;
      final maxZoom = description?.maxZoom ?? 8.0;
      return DuetCameraPreview(
        media: controller.media,
        controller: controller,
        textureIds: ids,
        camera: camera,
        cameraId: _isSecondary ? description?.id : null,
        rotationDegrees: description?.uprightRotation(
          value.deviceRotationDegrees,
        ),
        mirror: description?.isFrontFacing ?? false,
        minZoom: minZoom,
        maxZoom: maxZoom < minZoom ? minZoom : maxZoom,
        overlay: overlay,
      );
    },
  );
}
