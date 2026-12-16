import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/settings/int_slider.dart';
import 'package:duet_media_example/settings/section_title.dart';
import 'package:duet_media_example/settings/timed_recording.dart';
import 'package:material_ui/material_ui.dart';

/// Records for a chosen number of seconds.
final class RecordingSection extends StatelessWidget {
  const factory RecordingSection({
    required TimedRecording recording,
    required DuetCameraValue camera,
    Key? key,
  }) = RecordingSection._;

  const RecordingSection._({
    required this.recording,
    required this.camera,
    super.key,
  });

  final TimedRecording recording;
  final DuetCameraValue camera;

  @override
  Widget build(BuildContext context) {
    final canRecord = camera.isPreviewing && !camera.isRecording;
    return ValueListenableBuilder(
      valueListenable: recording,
      builder: (context, seconds, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Recording'),
          IntSlider(
            label: 'recordFor (s)',
            value: seconds,
            min: 1,
            max: 30,
            onChanged: (seconds) => recording.value = seconds,
          ),
          FilledButton.tonalIcon(
            onPressed: canRecord ? recording.record : null,
            icon: const Icon(Icons.timer),
            label: Text('Record for ${seconds}s (awaits the file)'),
          ),
        ],
      ),
    );
  }
}
