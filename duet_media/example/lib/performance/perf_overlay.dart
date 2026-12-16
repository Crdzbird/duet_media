import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/performance/perf_stats.dart';
import 'package:duet_media_example/preview/overlay_label.dart';
import 'package:material_ui/material_ui.dart';

/// One line of measurements per analyzed camera: analyzed frames per
/// second, dropped frames, and the time spent copying and analyzing one.
final class PerfOverlay extends StatelessWidget {
  const factory PerfOverlay({required PerfStats perf, Key? key}) =
      PerfOverlay._;

  const PerfOverlay._({required this.perf, super.key});

  final PerfStats perf;

  String _line(DuetCameraPerfStats stats) {
    final fps = stats.analyzedFps.toStringAsFixed(1);
    final dropped = (stats.droppedRatio * 100).toStringAsFixed(0);
    final copy = (stats.stagingCopyUs / 1000).toStringAsFixed(1);
    final analyze = (stats.nativeAnalysisUs / 1000).toStringAsFixed(1);
    return 'cam ${stats.cameraId}: ${fps}fps drop $dropped% '
        'copy ${copy}ms analyze ${analyze}ms';
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: perf,
    builder: (context, stats, _) {
      if (stats == null) return const SizedBox.shrink();
      return OverlayLabel(
        text: stats.isEmpty
            ? 'perf: no analysis running'
            : stats.map(_line).join('\n'),
        style: const TextStyle(
          fontSize: 11,
          color: Colors.greenAccent,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
    },
  );
}
