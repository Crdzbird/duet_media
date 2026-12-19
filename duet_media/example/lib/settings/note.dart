import 'package:material_ui/material_ui.dart';

/// A short explanation under a group of options.
final class Note extends StatelessWidget {
  const factory Note(String text, {Key? key}) = Note._;

  const Note._(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}
