import 'package:material_ui/material_ui.dart';

/// A labelled slider for whole numbers, with the number next to it.
final class IntSlider extends StatelessWidget {
  const factory IntSlider({
    required String label,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
    int step,
    Key? key,
  }) = IntSlider._;

  const IntSlider._({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    super.key,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 110, child: Text(label)),
      Expanded(
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: ((max - min) / step).round(),
          label: '$value',
          onChanged: (position) => onChanged(position.round()),
        ),
      ),
      SizedBox(width: 46, child: Text('$value', textAlign: TextAlign.end)),
    ],
  );
}
