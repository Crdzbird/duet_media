import 'package:duet_media_example/app/camera_demo.dart';
import 'package:duet_media_example/settings/analysis_section.dart';
import 'package:duet_media_example/settings/auto_capture_section.dart';
import 'package:duet_media_example/settings/camera_section.dart';
import 'package:duet_media_example/settings/note.dart';
import 'package:duet_media_example/settings/recording_section.dart';
import 'package:duet_media_example/settings/streaming_section.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the sheet with the options that are set up once.
Future<void> showOptionsSheet(BuildContext context, CameraDemo demo) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (_, scroll) => OptionsSheet(demo: demo, scroll: scroll),
      ),
    );

/// The content of the sheet: one section per feature.
final class OptionsSheet extends StatelessWidget {
  const factory OptionsSheet({
    required CameraDemo demo,
    required ScrollController scroll,
    Key? key,
  }) = OptionsSheet._;

  const OptionsSheet._({required this.demo, required this.scroll, super.key});

  final CameraDemo demo;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: demo.controller,
    builder: (context, camera, _) => ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Text('Options', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          'Everything the control row has no room for.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (!camera.isPreviewing)
          const Note('Most of these need a running preview.'),
        StreamingSection(streaming: demo.streaming, camera: camera),
        AutoCaptureSection(
          autoCapture: demo.settings.autoCapture,
          camera: camera,
        ),
        RecordingSection(
          recording: demo.settings.timedRecording,
          camera: camera,
        ),
        CameraSection(switches: demo.settings.switches, camera: camera),
        AnalysisSection(
          pause: demo.settings.analysisPause,
          detection: demo.detection,
          camera: camera,
        ),
      ],
    ),
  );
}
