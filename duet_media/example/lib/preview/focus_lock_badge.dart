import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/preview/overlay_label.dart';
import 'package:material_ui/material_ui.dart';

/// Shown while focus and exposure are both locked, by a long press on the
/// preview or by the two switches in the options sheet.
final class FocusLockBadge extends StatelessWidget {
  const factory FocusLockBadge({
    required DuetCameraController controller,
    Key? key,
  }) = FocusLockBadge._;

  const FocusLockBadge._({required this.controller, super.key});

  final DuetCameraController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, camera, _) => Visibility(
      visible:
          camera.isPreviewing && camera.focusLocked && camera.exposureLocked,
      child: OverlayLabel(
        text: 'AE/AF LOCK',
        color: Colors.amber.shade700,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: Colors.black,
        ),
      ),
    ),
  );
}
