import 'package:detection_demo/detection_readout.dart';
import 'package:detection_demo/object_detector.dart';
import 'package:duet_media/camera.dart';
import 'package:duet_media/detection.dart';
import 'package:material_ui/material_ui.dart';

/// The start button, the results, and the settings.
final class DetectionPanel extends StatelessWidget {
  const factory DetectionPanel({
    required ObjectDetector detector,
    required DuetCameraValue camera,
    required DuetMedia media,
    Key? key,
  }) = DetectionPanel._;

  const DetectionPanel._({
    required this.detector,
    required this.camera,
    required this.media,
    super.key,
  });

  final ObjectDetector detector;
  final DuetCameraValue camera;
  final DuetMedia media;

  @override
  Widget build(BuildContext context) {
    final settings = detector.settings;
    final hasRuntime = camera.capabilities?.supportsObjectDetection ?? false;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(
              hasRuntime ? Icons.check_circle : Icons.error_outline,
              color: hasRuntime ? Colors.green : Colors.orange,
            ),
            title: Text('supportsObjectDetection = $hasRuntime'),
            trailing: FilledButton(
              onPressed: camera.isInitialized ? detector.toggle : null,
              child: Text(camera.isAnalyzing ? 'Stop' : 'Detect'),
            ),
          ),
          DetectionReadout(media: media, isAnalyzing: camera.isAnalyzing),
          SegmentedButton(
            segments: [
              for (final profile in DuetPowerProfile.values)
                ButtonSegment(value: profile, label: Text(profile.name)),
            ],
            selected: {settings.profile},
            onSelectionChanged: (chosen) =>
                detector.change(settings.copyWith(profile: chosen.first)),
          ),
          SwitchListTile(
            dense: true,
            value: settings.personOnly,
            onChanged: (on) =>
                detector.change(settings.copyWith(personOnly: on)),
            title: const Text('People only'),
            subtitle: const Text('Other objects are dropped natively'),
          ),
          SwitchListTile(
            dense: true,
            value: settings.autoPhoto,
            onChanged: (on) =>
                detector.change(settings.copyWith(autoPhoto: on)),
            title: const Text('Auto-photo on detection'),
            subtitle: const Text('After 2 hits in a row, then a 5 s pause'),
          ),
          Text(camera.lastError?.message ?? detector.status),
        ],
      ),
    );
  }
}
