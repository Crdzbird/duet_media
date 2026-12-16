import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/settings/camera_switches.dart';
import 'package:duet_media_example/settings/option_switch.dart';
import 'package:duet_media_example/settings/section_title.dart';
import 'package:material_ui/material_ui.dart';

/// The torch, and the locks for focus and exposure.
final class CameraSection extends StatelessWidget {
  const factory CameraSection({
    required CameraSwitches switches,
    required DuetCameraValue camera,
    Key? key,
  }) = CameraSection._;

  const CameraSection._({
    required this.switches,
    required this.camera,
    super.key,
  });

  final CameraSwitches switches;
  final DuetCameraValue camera;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('Camera controls'),
      OptionSwitch(
        title: 'Torch',
        details: 'Continuous light, distinct from flash',
        value: camera.torchEnabled,
        onChanged: camera.isPreviewing
            ? (on) => switches.setTorch(enabled: on)
            : null,
      ),
      OptionSwitch(
        title: 'Lock focus',
        details: 'Holds the current lens position',
        value: camera.focusLocked,
        onChanged: camera.isPreviewing
            ? (on) => switches.lockFocus(locked: on)
            : null,
      ),
      OptionSwitch(
        title: 'Lock exposure',
        details: 'Freezes AE at its current values',
        value: camera.exposureLocked,
        onChanged: camera.isPreviewing
            ? (on) => switches.lockExposure(locked: on)
            : null,
      ),
    ],
  );
}
