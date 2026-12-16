import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/camera_targets.dart';
import 'package:duet_media_example/settings/choice_row.dart';
import 'package:duet_media_example/settings/note.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses the camera to stream, and explains why some choices are not
/// available in this session.
final class StreamCameraChoice extends StatelessWidget {
  const factory StreamCameraChoice({
    required DuetCameraValue camera,
    required DuetDetectionCamera? selected,
    required ValueChanged<DuetDetectionCamera> onChanged,
    Key? key,
  }) = StreamCameraChoice._;

  const StreamCameraChoice._({
    required this.camera,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final DuetCameraValue camera;
  final DuetDetectionCamera? selected;
  final ValueChanged<DuetDetectionCamera> onChanged;

  String _nameOf(DuetDetectionCamera target) =>
      target == DuetDetectionCamera.both && !camera.isDualSession
      ? 'both*'
      : target.name;

  String get _explanation {
    if (!camera.isPreviewing) return 'Start a preview to choose a target.';
    if (camera.isDualSession) {
      return 'Dual session: "both" streams the two cameras at once. Each '
          'frame has a cameraId to tell them apart.';
    }
    final lens = camera.activeCamera?.lensDirection.name ?? 'active';
    return '*Single-camera session: "both" streams the $lens camera only, '
        'not two. $_reason';
  }

  String get _reason {
    final limit = camera.capabilities?.maxConcurrentCameras ?? 1;
    if (limit > 1) {
      return 'This session opened one camera. Initialize in dual mode to '
          'stream two.';
    }
    return 'This device runs $limit camera at a time (maxConcurrentCameras = '
        '$limit), so a dual session is not available here at all.';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ChoiceRow(
        label: 'Camera',
        choices: DuetDetectionCamera.values,
        selected: selected,
        nameOf: _nameOf,
        isEnabled: (target) => camera.isPreviewing && camera.canTarget(target),
        onChanged: onChanged,
      ),
      Note(_explanation),
    ],
  );
}
