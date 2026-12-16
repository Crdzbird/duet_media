import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/camera_targets.dart';
import 'package:duet_media_example/detection/object_detection.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses which camera is analyzed. Choices that would give no results in
/// this session are disabled.
final class DetectionCameraMenu extends StatelessWidget {
  const factory DetectionCameraMenu({
    required ObjectDetection detection,
    required DuetCameraValue camera,
    Key? key,
  }) = DetectionCameraMenu._;

  const DetectionCameraMenu._({
    required this.detection,
    required this.camera,
    super.key,
  });

  final ObjectDetection detection;
  final DuetCameraValue camera;

  String _nameOf(DuetDetectionCamera target) =>
      target == DuetDetectionCamera.both && !camera.isDualSession
      ? '${target.name} (this session has one camera)'
      : target.name;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: detection,
    builder: (context, config, _) => PopupMenuButton<DuetDetectionCamera>(
      initialValue: config.camera,
      enabled: !camera.isAnalyzing,
      tooltip: 'Detection camera',
      icon: Icon(switch (config.camera) {
        null => Icons.photo_camera,
        DuetDetectionCamera.back => Icons.camera_rear,
        DuetDetectionCamera.front => Icons.camera_front,
        DuetDetectionCamera.both => Icons.cameraswitch,
      }),
      onSelected: (target) =>
          detection.value = config.copyWith(camera: () => target),
      itemBuilder: (_) => [
        for (final target in DuetDetectionCamera.values)
          PopupMenuItem(
            value: target,
            enabled: camera.canTarget(target),
            child: Text(_nameOf(target)),
          ),
      ],
    ),
  );
}
