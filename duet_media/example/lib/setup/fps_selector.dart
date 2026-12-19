import 'package:duet_media_example/setup/session_setup.dart';
import 'package:duet_media_example/setup/setup_options.dart';
import 'package:material_ui/material_ui.dart';

/// Offers 60 fps when the camera reports it. The frame rate is fixed when
/// the session is opened, so the choice is made before that.
final class FpsSelector extends StatelessWidget {
  const factory FpsSelector({
    required SessionSetup setup,
    required SetupOptions options,
    Key? key,
  }) = FpsSelector._;

  const FpsSelector._({required this.setup, required this.options, super.key});

  final SessionSetup setup;
  final SetupOptions options;

  @override
  Widget build(BuildContext context) {
    final capabilities = options.capabilities;
    final camera =
        capabilities?.backCamera ?? capabilities?.cameras.firstOrNull;
    if ((camera?.maxFps ?? 30) < 60) return const SizedBox.shrink();
    final highSpeed = camera?.maxHighSpeedFps;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Capture fps'),
              for (final fps in const [30, 60])
                ChoiceChip(
                  label: Text('$fps'),
                  selected: options.fps == fps,
                  onSelected: options.isDual
                      ? null
                      : (_) => setup.selectFps(fps),
                ),
            ],
          ),
          if (highSpeed != null)
            Text(
              'The device also has $highSpeed fps slow motion. It needs a '
              'high-speed session, which is not supported here.',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
        ],
      ),
    );
  }
}
