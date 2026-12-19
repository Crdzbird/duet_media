import 'package:duet_media_example/app/camera_demo.dart';
import 'package:duet_media_example/capture/exposure_slider.dart';
import 'package:duet_media_example/capture/filming_controls.dart';
import 'package:duet_media_example/setup/setup_controls.dart';
import 'package:material_ui/material_ui.dart';

/// The bottom of the page: the setup buttons before the preview runs, the
/// filming buttons while it does.
final class ControlBar extends StatelessWidget {
  const factory ControlBar({required CameraDemo demo, Key? key}) = ControlBar._;

  const ControlBar._({required this.demo, super.key});

  final CameraDemo demo;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: ValueListenableBuilder(
        valueListenable: demo.controller,
        builder: (context, camera, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!camera.isPreviewing)
              SetupControls(setup: demo.setup, camera: camera),
            if (camera.isPreviewing) ...[
              ExposureSlider(exposure: demo.capture.exposure, camera: camera),
              FilmingControls(demo: demo, camera: camera),
            ],
          ],
        ),
      ),
    ),
  );
}
