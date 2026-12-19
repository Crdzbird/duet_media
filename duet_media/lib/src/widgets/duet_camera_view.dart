import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/extensions/duet_camera_orientation.dart';
import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetCameraDescription;
import 'package:flutter/widgets.dart';

/// A [DuetCameraPreview] that configures itself from a
/// [DuetCameraController].
///
/// It keeps the image upright, mirrors front cameras, limits the pinch zoom
/// to what the camera can do, and follows a camera switch. Use `DuetCamera`
/// to have the camera opened and closed for you as well.
///
/// ```dart
/// DuetCameraView(
///   controller: controller,
///   overlay: DuetDetectionOverlay(results: controller.analysisStream),
/// )
/// ```
///
/// In a dual session, [camera] selects which of the two to show.
final class DuetCameraView extends StatelessWidget {
  /// Creates a preview driven by [controller].
  const factory DuetCameraView({
    required DuetCameraController controller,
    DuetPreviewCamera camera,
    DuetPreviewFit fit,
    Widget? overlay,
    Widget placeholder,
    Key? key,
  }) = DuetCameraView._;

  const DuetCameraView._({
    required this.controller,
    this.camera = DuetPreviewCamera.primary,
    this.fit = DuetPreviewFit.contain,
    this.overlay,
    this.placeholder = const SizedBox.shrink(),
    super.key,
  });

  /// The controller that owns the session.
  final DuetCameraController controller;

  /// Which camera of the session to show.
  final DuetPreviewCamera camera;

  /// Whether to show the whole image or to fill the space with it.
  final DuetPreviewFit fit;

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
        fit: fit,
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
