import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/camera_targets.dart';
import 'package:duet_media_example/preview/camera_pane.dart';
import 'package:material_ui/material_ui.dart';

/// One camera, or the back and front cameras side by side in a dual
/// session. An icon takes their place while the preview is stopped.
final class PreviewArea extends StatelessWidget {
  const factory PreviewArea({
    required DuetCameraController controller,
    Key? key,
  }) = PreviewArea._;

  const PreviewArea._({required this.controller, super.key});

  final DuetCameraController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, camera, _) {
      if (!camera.isPreviewing) {
        return const Center(
          child: Icon(Icons.videocam_off, size: 64, color: Colors.white24),
        );
      }
      if (!camera.isDualSession) {
        return CameraPane(
          controller: controller,
          cameraId: camera.activeCameraId,
        );
      }
      return Row(
        children: [
          Expanded(
            child: CameraPane(
              controller: controller,
              cameraId: camera.activeCameraId,
              label: 'Back',
            ),
          ),
          const VerticalDivider(width: 2),
          Expanded(
            child: CameraPane(
              controller: controller,
              camera: DuetPreviewCamera.secondary,
              cameraId: camera.capabilities?.frontCamera?.id,
              label: 'Front',
            ),
          ),
        ],
      );
    },
  );
}
