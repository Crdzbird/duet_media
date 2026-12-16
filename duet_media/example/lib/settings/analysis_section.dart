import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/detection/object_detection.dart';
import 'package:duet_media_example/settings/analysis_pause.dart';
import 'package:duet_media_example/settings/note.dart';
import 'package:duet_media_example/settings/option_switch.dart';
import 'package:duet_media_example/settings/section_title.dart';
import 'package:material_ui/material_ui.dart';

/// Suspends a running analysis, or gives it another model.
final class AnalysisSection extends StatelessWidget {
  const factory AnalysisSection({
    required AnalysisPause pause,
    required ObjectDetection detection,
    required DuetCameraValue camera,
    Key? key,
  }) = AnalysisSection._;

  const AnalysisSection._({
    required this.pause,
    required this.detection,
    required this.camera,
    super.key,
  });

  final AnalysisPause pause;
  final ObjectDetection detection;
  final DuetCameraValue camera;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('Analysis'),
      ValueListenableBuilder(
        valueListenable: pause,
        builder: (context, isSuspended, _) => OptionSwitch(
          title: 'Suspend analysis',
          details: 'Stops the work and keeps the model loaded',
          value: isSuspended,
          onChanged: camera.isAnalyzing
              ? (on) => pause.setSuspended(suspended: on)
              : null,
        ),
      ),
      FilledButton.tonalIcon(
        onPressed: camera.isAnalyzing ? detection.swapModel : null,
        icon: const Icon(Icons.swap_horiz),
        label: const Text('Hot-swap detection model'),
      ),
      const Note(
        'Both need analysis running. Suspend/resume keeps the model in '
        'memory; the swap replaces it without dropping the session.',
      ),
    ],
  );
}
