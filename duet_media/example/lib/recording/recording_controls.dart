import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/camera_targets.dart';
import 'package:duet_media_example/common/control_button.dart';
import 'package:duet_media_example/recording/recording_options_menu.dart';
import 'package:duet_media_example/recording/video_recording.dart';
import 'package:material_ui/material_ui.dart';

/// Record and its options, or pause and stop while a recording runs.
final class RecordingControls extends StatelessWidget {
  const factory RecordingControls({
    required VideoRecording recording,
    required DuetCameraValue camera,
    Key? key,
  }) = RecordingControls._;

  const RecordingControls._({
    required this.recording,
    required this.camera,
    super.key,
  });

  final VideoRecording recording;
  final DuetCameraValue camera;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (!camera.isRecording) ...[
        ControlButton(
          icon: Icons.fiber_manual_record,
          color: Colors.red,
          label: 'Record',
          onPressed: recording.start,
        ),
        RecordingOptionsMenu(
          recording: recording,
          isDualSession: camera.isDualSession,
        ),
      ],
      if (camera.isRecording) ...[
        ControlButton(
          icon: camera.isPaused ? Icons.play_arrow : Icons.pause,
          label: camera.isPaused ? 'Resume' : 'Pause',
          onPressed: recording.pauseOrResume,
        ),
        ControlButton(
          icon: Icons.stop,
          color: Colors.red,
          label: 'Stop',
          onPressed: recording.stop,
        ),
      ],
    ],
  );
}
