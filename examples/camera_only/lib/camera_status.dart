import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// What happened last: an error, a recording or a photo.
final class CameraStatus extends StatelessWidget {
  const factory CameraStatus({required DuetCameraValue camera, Key? key}) =
      CameraStatus._;

  const CameraStatus._({required this.camera, super.key});

  final DuetCameraValue camera;

  String get _text {
    final error = camera.lastError;
    if (error != null) return error.message;
    if (camera.isRecording) return 'Recording...';
    final file = camera.lastVideoPath ?? camera.lastPhotoPath;
    return file == null ? 'Ready' : 'Saved ${file.split('/').last}';
  }

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(12), child: Text(_text));
}
