import 'package:duet_media_example/common/status_line.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the latest [StatusLine] message under the preview.
final class StatusBar extends StatelessWidget {
  const factory StatusBar({required StatusLine status, Key? key}) = StatusBar._;

  const StatusBar._({required this.status, super.key});

  final StatusLine status;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    color: Colors.black26,
    child: ValueListenableBuilder(
      valueListenable: status,
      builder: (context, message, _) => Text(
        message,
        style: Theme.of(context).textTheme.bodySmall,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    ),
  );
}
