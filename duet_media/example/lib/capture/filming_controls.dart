import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/app/camera_demo.dart';
import 'package:duet_media_example/capture/flash_button.dart';
import 'package:duet_media_example/common/camera_targets.dart';
import 'package:duet_media_example/common/control_button.dart';
import 'package:duet_media_example/recording/recording_controls.dart';
import 'package:material_ui/material_ui.dart';

/// The buttons used while filming.
final class FilmingControls extends StatelessWidget {
  const factory FilmingControls({
    required CameraDemo demo,
    required DuetCameraValue camera,
    Key? key,
  }) = FilmingControls._;

  const FilmingControls._({
    required this.demo,
    required this.camera,
    super.key,
  });

  final CameraDemo demo;
  final DuetCameraValue camera;

  /// A dual session shows both cameras, and a recording cannot change
  /// camera, so there is nothing to flip then.
  bool get _canFlip {
    final capabilities = camera.capabilities;
    final hasBoth =
        capabilities?.frontCamera != null && capabilities?.backCamera != null;
    return hasBoth && !camera.isDualSession && !camera.isRecording;
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
    children: [
      RecordingControls(recording: demo.recording, camera: camera),
      ControlButton(
        icon: Icons.camera_alt,
        label: 'Photo',
        onPressed: demo.capture.photo.take,
      ),
      FlashButton(photo: demo.capture.photo),
      ControlButton(
        icon: camera.zoom > 1.5 ? Icons.zoom_out : Icons.zoom_in,
        label: 'Ramp',
        onPressed: demo.capture.zoom.ramp,
      ),
      if (_canFlip)
        ControlButton(
          icon: Icons.cameraswitch,
          label: 'Flip',
          onPressed: demo.capture.flip.flip,
        ),
      ControlButton(
        icon: Icons.close,
        label: 'End',
        onPressed: demo.setup.stopPreview,
      ),
    ],
  );
}
