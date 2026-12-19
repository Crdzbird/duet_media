import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/widgets/camera/duet_camera.dart';
import 'package:duet_media/src/widgets/duet_animated_detection_overlay.dart';
import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media/src/widgets/duet_camera_view.dart';
import 'package:flutter/widgets.dart';

/// The picture of one camera, with that of a second one in its corner.
final class CameraPicture extends StatelessWidget {
  /// Creates the picture of [controller] as [settings] asks.
  const factory CameraPicture({
    required DuetCameraController controller,
    required DuetCamera settings,
    Key? key,
  }) = CameraPicture._;

  const CameraPicture._({
    required this.controller,
    required this.settings,
    super.key,
  });

  /// Drives the camera.
  final DuetCameraController controller;

  /// What to show.
  final DuetCamera settings;

  Widget? _overlay(BuildContext context) {
    final overlay = settings.overlayBuilder?.call(context, controller);
    if (overlay != null || settings.analysis == null) return overlay;
    return DuetAnimatedDetectionOverlay(
      results: controller.analysisStream,
      cameraId: controller.value.activeCameraId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final main = Center(
      child: DuetCameraView(
        controller: controller,
        fit: settings.fit,
        overlay: _overlay(context),
      ),
    );
    if (!controller.value.isDualSession) return main;
    return Stack(
      fit: StackFit.expand,
      children: [
        main,
        SafeArea(
          minimum: const EdgeInsets.all(16),
          child: Align(
            alignment: Alignment.topRight,
            child: FractionallySizedBox(
              widthFactor: 0.3,
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(12)),
                child: DuetCameraView(
                  controller: controller,
                  camera: DuetPreviewCamera.secondary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
