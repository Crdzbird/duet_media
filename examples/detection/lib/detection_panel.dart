import 'package:detection_demo/detection_readout.dart';
import 'package:detection_demo/object_detector.dart';
import 'package:duet_media/camera.dart';
import 'package:duet_media/detection.dart';
import 'package:material_ui/material_ui.dart';

/// The start button, the results, and the settings.
final class DetectionPanel extends StatelessWidget {
  const factory DetectionPanel({
    required ObjectDetector detector,
    required DuetCameraController controller,
    Key? key,
  }) = DetectionPanel._;

  const DetectionPanel._({
    required this.detector,
    required this.controller,
    super.key,
  });

  final ObjectDetector detector;
  final DuetCameraController controller;

  static const _noRuntime = 'No model runtime here: add duet_media_detection.';

  @override
  Widget build(BuildContext context) {
    final camera = controller.value;
    final error = camera.lastError;
    final settings = detector.settings;
    final hasRuntime = camera.capabilities?.supportsObjectDetection ?? false;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: Text(hasRuntime ? detector.status : _noRuntime),
            trailing: FilledButton(
              onPressed: hasRuntime ? detector.toggle : null,
              child: Text(camera.isAnalyzing ? 'Stop' : 'Detect'),
            ),
          ),
          DetectionReadout(controller: controller),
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
          ),
          SwitchListTile(
            dense: true,
            value: settings.autoPhoto,
            onChanged: (on) =>
                detector.change(settings.copyWith(autoPhoto: on)),
            title: const Text('Auto-photo on detection'),
          ),
          if (error != null) Text(error.message),
        ],
      ),
    );
  }
}
