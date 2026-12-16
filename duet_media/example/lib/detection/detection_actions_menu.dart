import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/detection/detection_action.dart';
import 'package:duet_media_example/detection/object_detection.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses what happens on a detection. Any combination works.
final class DetectionActionsMenu extends StatelessWidget {
  const factory DetectionActionsMenu({
    required ObjectDetection detection,
    required bool enabled,
    Key? key,
  }) = DetectionActionsMenu._;

  const DetectionActionsMenu._({
    required this.detection,
    required this.enabled,
    super.key,
  });

  final ObjectDetection detection;
  final bool enabled;

  void _toggle(DetectionAction action) {
    final config = detection.value;
    detection.value = config.copyWith(actions: action.toggle(config.actions));
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<DetectionAction>(
    enabled: enabled,
    tooltip: 'Detection actions',
    icon: const Icon(Icons.bolt),
    onSelected: _toggle,
    itemBuilder: (_) => [
      for (final action in DetectionAction.values)
        CheckedPopupMenuItem(
          value: action,
          checked: action.isOn(detection.value.actions),
          child: Text(action.label),
        ),
    ],
  );
}
