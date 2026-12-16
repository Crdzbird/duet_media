import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// Photo, record, flip and analysis, enabled once the camera is open.
final class CameraButtons extends StatelessWidget {
  const factory CameraButtons({
    required DuetCameraValue camera,
    required VoidCallback onPhoto,
    required VoidCallback onRecord,
    required VoidCallback onFlip,
    required VoidCallback onAnalysis,
    Key? key,
  }) = CameraButtons._;

  const CameraButtons._({
    required this.camera,
    required this.onPhoto,
    required this.onRecord,
    required this.onFlip,
    required this.onAnalysis,
    super.key,
  });

  /// What the camera is doing now. It comes from the camera itself, so the
  /// labels are right even when a recording stops on its own.
  final DuetCameraValue camera;

  final VoidCallback onPhoto;
  final VoidCallback onRecord;
  final VoidCallback onFlip;
  final VoidCallback onAnalysis;

  VoidCallback? _ifReady(VoidCallback action) =>
      camera.isInitialized ? action : null;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: _ifReady(onPhoto),
          icon: const Icon(Icons.photo_camera),
          label: const Text('Photo'),
        ),
        FilledButton.icon(
          onPressed: _ifReady(onRecord),
          icon: Icon(camera.isRecording ? Icons.stop : Icons.videocam),
          label: Text(camera.isRecording ? 'Stop' : 'Record'),
        ),
        OutlinedButton.icon(
          onPressed: _ifReady(onFlip),
          icon: const Icon(Icons.flip_camera_ios),
          label: const Text('Flip'),
        ),
        OutlinedButton.icon(
          onPressed: _ifReady(onAnalysis),
          icon: Icon(
            camera.isAnalyzing ? Icons.motion_photos_off : Icons.sensors,
          ),
          label: Text(camera.isAnalyzing ? 'Stop analysis' : 'Motion analysis'),
        ),
      ],
    ),
  );
}
