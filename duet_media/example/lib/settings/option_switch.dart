import 'package:material_ui/material_ui.dart';

/// A compact switch with a title and an explanation.
final class OptionSwitch extends StatelessWidget {
  const factory OptionSwitch({
    required String title,
    required String details,
    required bool value,
    required ValueChanged<bool>? onChanged,
    Key? key,
  }) = OptionSwitch._;

  const OptionSwitch._({
    required this.title,
    required this.details,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String title;
  final String details;
  final bool value;

  /// Null disables the switch.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    dense: true,
    value: value,
    onChanged: onChanged,
    title: Text(title),
    subtitle: Text(details),
  );
}
