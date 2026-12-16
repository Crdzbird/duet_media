import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/settings/auto_capture.dart';
import 'package:duet_media_example/settings/auto_capture_mode.dart';
import 'package:duet_media_example/settings/choice_row.dart';
import 'package:duet_media_example/settings/int_slider.dart';
import 'package:duet_media_example/settings/note.dart';
import 'package:duet_media_example/settings/section_title.dart';
import 'package:material_ui/material_ui.dart';

/// Photos taken on a timer or every few frames.
final class AutoCaptureSection extends StatelessWidget {
  const factory AutoCaptureSection({
    required AutoCapture autoCapture,
    required DuetCameraValue camera,
    Key? key,
  }) = AutoCaptureSection._;

  const AutoCaptureSection._({
    required this.autoCapture,
    required this.camera,
    super.key,
  });

  final AutoCapture autoCapture;
  final DuetCameraValue camera;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: autoCapture,
    builder: (context, plan, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Automatic photo capture'),
        ChoiceRow(
          label: 'Trigger',
          choices: AutoCaptureMode.values,
          selected: plan.mode,
          nameOf: (mode) => mode.label,
          onChanged: (mode) => autoCapture.value = plan.copyWith(mode: mode),
        ),
        switch (plan.mode) {
          AutoCaptureMode.timed => IntSlider(
            label: 'Interval (s)',
            value: plan.seconds,
            min: 1,
            max: 60,
            onChanged: (seconds) =>
                autoCapture.value = plan.copyWith(seconds: seconds),
          ),
          AutoCaptureMode.frameInterval => IntSlider(
            label: 'Frames',
            value: plan.frames,
            min: 5,
            max: 300,
            step: 5,
            onChanged: (frames) =>
                autoCapture.value = plan.copyWith(frames: frames),
          ),
        },
        FilledButton.tonalIcon(
          onPressed: camera.isPreviewing ? autoCapture.toggle : null,
          icon: Icon(plan.isRunning ? Icons.stop : Icons.burst_mode),
          label: Text(plan.isRunning ? 'Stop auto-capture' : 'Start'),
        ),
        const Note('Photos arrive on the same photoStream as manual ones.'),
      ],
    ),
  );
}
