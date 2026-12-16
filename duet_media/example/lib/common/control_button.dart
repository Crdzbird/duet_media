import 'package:material_ui/material_ui.dart';

/// A large icon with a caption, used for the filming buttons.
final class ControlButton extends StatelessWidget {
  const factory ControlButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    Color? color,
    Key? key,
  }) = ControlButton._;

  const ControlButton._({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        onPressed: onPressed,
        icon: Icon(icon, color: color),
        iconSize: 32,
      ),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  );
}
