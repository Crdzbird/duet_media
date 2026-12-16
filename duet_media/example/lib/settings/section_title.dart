import 'package:material_ui/material_ui.dart';

/// A divider, the name of a section, and an optional line of details.
final class SectionTitle extends StatelessWidget {
  const factory SectionTitle(String title, {String? details, Key? key}) =
      SectionTitle._;

  const SectionTitle._(this.title, {this.details, super.key});

  final String title;
  final String? details;

  @override
  Widget build(BuildContext context) {
    final line = details;
    final styles = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          Text(title, style: styles.titleMedium),
          if (line != null)
            Text(
              line,
              style: styles.bodySmall?.copyWith(fontFamily: 'monospace'),
            ),
        ],
      ),
    );
  }
}
