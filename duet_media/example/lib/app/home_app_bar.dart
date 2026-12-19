import 'package:duet_media_example/app/camera_demo.dart';
import 'package:duet_media_example/detection/detection_actions_menu.dart';
import 'package:duet_media_example/detection/detection_camera_menu.dart';
import 'package:duet_media_example/performance/perf_button.dart';
import 'package:duet_media_example/settings/options_sheet.dart';
import 'package:duet_media_example/setup/dual_mode_toggle.dart';
import 'package:material_ui/material_ui.dart';

/// The actions that are not part of filming: detection, streaming, options,
/// measurements and the single or dual choice.
final class HomeAppBar extends StatelessWidget implements PreferredSizeWidget {
  const factory HomeAppBar({required CameraDemo demo, Key? key}) = HomeAppBar._;

  const HomeAppBar._({required this.demo, super.key});

  final CameraDemo demo;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: demo.controller,
    builder: (context, camera, _) => AppBar(
      title: const Text('DuetMedia'),
      actions: [
        if (!camera.isPreviewing)
          IconButton(
            tooltip: 'Run scripted benchmark',
            icon: const Icon(Icons.science),
            onPressed: demo.benchmark.run,
          ),
        PerfButton(perf: demo.perf),
        if (camera.isPreviewing)
          IconButton(
            tooltip: 'Toggle person/object detection',
            icon: Icon(
              camera.isAnalyzing ? Icons.sensors : Icons.sensors_off,
              color: camera.isAnalyzing ? Colors.greenAccent : null,
            ),
            onPressed: demo.detection.toggle,
          ),
        IconButton(
          tooltip: 'Options',
          icon: const Icon(Icons.tune),
          onPressed: () => showOptionsSheet(context, demo),
        ),
        IconButton(
          tooltip: 'Manual stream',
          icon: Icon(camera.isStreaming ? Icons.cast_connected : Icons.cast),
          onPressed: camera.isPreviewing ? demo.streaming.toggle : null,
        ),
        DetectionActionsMenu(
          detection: demo.detection,
          enabled: !camera.isAnalyzing,
        ),
        DetectionCameraMenu(detection: demo.detection, camera: camera),
        DualModeToggle(setup: demo.setup, enabled: !camera.isPreviewing),
      ],
    ),
  );
}
