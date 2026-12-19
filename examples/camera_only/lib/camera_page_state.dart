import 'package:camera_only/camera_buttons.dart';
import 'package:camera_only/camera_page.dart';
import 'package:camera_only/camera_status.dart';
import 'package:camera_only/runtime_label.dart';
import 'package:duet_media/camera.dart';
import 'package:duet_media/detection.dart';
import 'package:material_ui/material_ui.dart';

/// The whole camera: [DuetCamera] asks for the permission, opens the camera,
/// shows it and closes it. The app only adds its buttons.
///
/// Another key makes it open the camera anew, here with one camera or both.
/// The motion analysis is plain C++ and needs no model, so it works in this
/// app too.
final class CameraPageState extends State<CameraPage> {
  bool _findsMotion = false;
  bool _showsBoth = false;

  static const _motion = DuetFrameAnalysisConfig(
    enableHumanDetection: true,
    motionThreshold: 0.02,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Camera only')),
    body: SafeArea(
      child: DuetCamera(
        key: ValueKey(_showsBoth),
        dual: _showsBoth,
        analysis: _findsMotion ? _motion : null,
        builder: (context, controller) => Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            RuntimeLabel(controller: controller),
            CameraButtons(
              controller: controller,
              onMotion: () => setState(() => _findsMotion = !_findsMotion),
              onBoth: () => setState(() => _showsBoth = !_showsBoth),
            ),
            CameraStatus(camera: controller.value),
          ],
        ),
      ),
    ),
  );
}
