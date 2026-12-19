import 'package:duet_media_example/app/camera_demo.dart';
import 'package:duet_media_example/capture/flip_veil.dart';
import 'package:duet_media_example/performance/perf_overlay.dart';
import 'package:duet_media_example/preview/focus_lock_badge.dart';
import 'package:duet_media_example/preview/preview_area.dart';
import 'package:duet_media_example/streaming/stream_thumbnails.dart';
import 'package:material_ui/material_ui.dart';

/// The preview with everything that is drawn over it.
final class PreviewStack extends StatelessWidget {
  const factory PreviewStack({required CameraDemo demo, Key? key}) =
      PreviewStack._;

  const PreviewStack._({required this.demo, super.key});

  final CameraDemo demo;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      PreviewArea(controller: demo.controller),
      Positioned(
        top: 8,
        right: 8,
        child: FocusLockBadge(controller: demo.controller),
      ),
      FlipVeil(flip: demo.capture.flip),
      Positioned(left: 8, top: 8, child: PerfOverlay(perf: demo.perf)),
      Positioned(
        right: 8,
        bottom: 8,
        child: StreamThumbnails(
          controller: demo.controller,
          frames: demo.frames,
        ),
      ),
    ],
  );
}
