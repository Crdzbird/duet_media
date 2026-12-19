import 'package:material_ui/material_ui.dart';

/// A label and one chip per choice.
///
/// A choice that cannot be used now is shown disabled and not hidden, so
/// the user learns that it exists.
final class ChoiceRow<T> extends StatelessWidget {
  const factory ChoiceRow({
    required String label,
    required List<T> choices,
    required T? selected,
    required String Function(T) nameOf,
    required ValueChanged<T> onChanged,
    bool Function(T)? isEnabled,
    Key? key,
  }) = ChoiceRow<T>._;

  const ChoiceRow._({
    required this.label,
    required this.choices,
    required this.selected,
    required this.nameOf,
    required this.onChanged,
    this.isEnabled,
    super.key,
  });

  final String label;
  final List<T> choices;
  final T? selected;
  final String Function(T) nameOf;
  final ValueChanged<T> onChanged;
  final bool Function(T)? isEnabled;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 110, child: Text(label)),
      Expanded(
        child: Wrap(
          spacing: 6,
          children: [
            for (final choice in choices)
              ChoiceChip(
                label: Text(nameOf(choice)),
                selected: choice == selected,
                onSelected: (isEnabled?.call(choice) ?? true)
                    ? (_) => onChanged(choice)
                    : null,
              ),
          ],
        ),
      ),
    ],
  );
}
