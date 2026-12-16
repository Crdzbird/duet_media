import 'package:duet_media_example/recording/recording_option.dart';
import 'package:duet_media_example/recording/video_recording.dart';
import 'package:material_ui/material_ui.dart';

/// Turns the options of the next recording on and off.
final class RecordingOptionsMenu extends StatelessWidget {
  const factory RecordingOptionsMenu({
    required VideoRecording recording,
    required bool isDualSession,
    Key? key,
  }) = RecordingOptionsMenu._;

  const RecordingOptionsMenu._({
    required this.recording,
    required this.isDualSession,
    super.key,
  });

  final VideoRecording recording;
  final bool isDualSession;

  @override
  Widget build(BuildContext context) => PopupMenuButton<RecordingOption>(
    tooltip: 'Recording options',
    icon: const Icon(Icons.tune, size: 20),
    onSelected: recording.toggleOption,
    itemBuilder: (_) => [
      for (final option in RecordingOption.values)
        if (isDualSession || !option.dualOnly)
          CheckedPopupMenuItem(
            value: option,
            checked: recording.value.contains(option),
            child: Text(option.label),
          ),
    ],
  );
}
