import 'package:material_ui/material_ui.dart';

/// Short text on a colored box, readable over any picture.
final class OverlayLabel extends StatelessWidget {
  const factory OverlayLabel({
    required String text,
    TextStyle style,
    Color color,
    Key? key,
  }) = OverlayLabel._;

  const OverlayLabel._({
    required this.text,
    this.style = const TextStyle(color: Colors.white, fontSize: 12),
    this.color = Colors.black54,
    super.key,
  });

  final String text;
  final TextStyle style;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(text, style: style),
  );
}
