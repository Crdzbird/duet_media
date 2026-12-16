import 'package:duet_media_example/setup/session_setup.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses a dual session. Hidden on devices that cannot run two cameras.
final class DualModeToggle extends StatelessWidget {
  const factory DualModeToggle({
    required SessionSetup setup,
    required bool enabled,
    Key? key,
  }) = DualModeToggle._;

  const DualModeToggle._({
    required this.setup,
    required this.enabled,
    super.key,
  });

  final SessionSetup setup;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: setup,
    builder: (context, options, _) {
      if (!options.supportsDual) return const SizedBox.shrink();
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Dual',
            style: TextStyle(color: enabled ? null : Colors.white38),
          ),
          Switch(
            value: options.isDual,
            onChanged: enabled
                ? (isDual) => setup.selectDual(isDual: isDual)
                : null,
          ),
        ],
      );
    },
  );
}
