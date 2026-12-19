import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// Photo, record, flip and motion analysis.
final class CameraButtons extends StatelessWidget {
  const factory CameraButtons({
    required DuetCameraController controller,
    required VoidCallback onMotion,
    required VoidCallback onBoth,
    Key? key,
  }) = CameraButtons._;

  const CameraButtons._({
    required this.controller,
    required this.onMotion,
    required this.onBoth,
    super.key,
  });

  final DuetCameraController controller;
  final VoidCallback onMotion;

  /// Changes between one camera and both. Few devices can run both.
  final VoidCallback onBoth;

  @override
  Widget build(BuildContext context) {
    final camera = controller.value;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          FilledButton.icon(
            onPressed: controller.takePicture,
            icon: const Icon(Icons.photo_camera),
            label: const Text('Photo'),
          ),
          FilledButton.icon(
            onPressed: camera.isRecording
                ? controller.stopRecording
                : controller.startRecording,
            icon: Icon(camera.isRecording ? Icons.stop : Icons.videocam),
            label: Text(camera.isRecording ? 'Stop' : 'Record'),
          ),
          FilledButton.tonalIcon(
            onPressed: camera.isRecording || camera.isDualSession
                ? null
                : controller.flipCamera,
            icon: const Icon(Icons.flip_camera_ios),
            label: const Text('Flip'),
          ),
          FilledButton.tonalIcon(
            onPressed: onMotion,
            icon: const Icon(Icons.sensors),
            label: Text(camera.isAnalyzing ? 'Stop motion' : 'Motion'),
          ),
          if (camera.capabilities?.supportsDualCamera ?? false)
            FilledButton.tonalIcon(
              onPressed: camera.isRecording ? null : onBoth,
              icon: const Icon(Icons.picture_in_picture),
              label: Text(camera.isDualSession ? 'One camera' : 'Both cameras'),
            ),
        ],
      ),
    );
  }
}
