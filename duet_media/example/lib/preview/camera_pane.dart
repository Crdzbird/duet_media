import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/preview/overlay_label.dart';
import 'package:material_ui/material_ui.dart';

/// The live preview of one camera, with the boxes of detected objects.
///
/// [DuetCameraView] handles rotation, mirroring and the gestures: pinch to
/// zoom, tap to focus, double tap to reset the zoom, and long press to lock
/// focus and exposure.
final class CameraPane extends StatelessWidget {
  const factory CameraPane({
    required DuetCameraController controller,
    required String? cameraId,
    DuetPreviewCamera camera,
    String? label,
    Key? key,
  }) = CameraPane._;

  const CameraPane._({
    required this.controller,
    required this.cameraId,
    this.camera = DuetPreviewCamera.primary,
    this.label,
    super.key,
  });

  final DuetCameraController controller;

  /// Keeps the boxes of one camera off the preview of the other.
  final String? cameraId;

  final DuetPreviewCamera camera;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final name = label;
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: DuetCameraView(
            controller: controller,
            camera: camera,
            overlay: DuetDetectionOverlay(
              results: controller.media.analysisStream,
              cameraId: cameraId,
            ),
          ),
        ),
        if (name != null)
          Positioned(left: 8, top: 8, child: OverlayLabel(text: name)),
      ],
    );
  }
}
