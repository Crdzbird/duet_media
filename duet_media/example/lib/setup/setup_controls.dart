import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/setup/fps_selector.dart';
import 'package:duet_media_example/setup/session_setup.dart';
import 'package:material_ui/material_ui.dart';

/// The buttons shown before the preview runs: open the session, start the
/// preview, and choose the frame rate. Opening again replaces the session, for
/// example to change from one camera to two.
final class SetupControls extends StatelessWidget {
  const factory SetupControls({
    required SessionSetup setup,
    required DuetCameraValue camera,
    Key? key,
  }) = SetupControls._;

  const SetupControls._({required this.setup, required this.camera, super.key});

  final SessionSetup setup;
  final DuetCameraValue camera;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: setup,
    builder: (context, options, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 12,
          children: [
            ElevatedButton.icon(
              onPressed: setup.initialize,
              icon: const Icon(Icons.camera),
              label: Text(options.isDual ? 'Init Dual' : 'Init Single'),
            ),
            ElevatedButton.icon(
              onPressed: camera.isInitialized ? setup.startPreview : null,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Preview'),
            ),
          ],
        ),
        FpsSelector(setup: setup, options: options),
      ],
    ),
  );
}
