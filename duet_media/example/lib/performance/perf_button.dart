import 'package:duet_media_example/performance/perf_stats.dart';
import 'package:material_ui/material_ui.dart';

/// Shows and hides the measurements.
final class PerfButton extends StatelessWidget {
  const factory PerfButton({required PerfStats perf, Key? key}) = PerfButton._;

  const PerfButton._({required this.perf, super.key});

  final PerfStats perf;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: perf,
    builder: (context, _, _) => IconButton(
      tooltip: 'Performance overlay',
      icon: Icon(Icons.speed, color: perf.isShown ? Colors.greenAccent : null),
      onPressed: perf.toggle,
    ),
  );
}
