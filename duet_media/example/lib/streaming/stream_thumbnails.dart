import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/streaming/stream_frames.dart';
import 'package:duet_media_example/streaming/stream_thumbnail.dart';
import 'package:material_ui/material_ui.dart';

/// One thumbnail per camera that streams.
final class StreamThumbnails extends StatelessWidget {
  const factory StreamThumbnails({
    required DuetCameraController controller,
    required StreamFrames frames,
    Key? key,
  }) = StreamThumbnails._;

  const StreamThumbnails._({
    required this.controller,
    required this.frames,
    super.key,
  });

  final DuetCameraController controller;
  final StreamFrames frames;

  Widget _thumbnail(DuetStreamFrame frame) {
    final front = controller.value.capabilities?.frontCamera;
    final isFront = front != null && frame.cameraId == front.id;
    return StreamThumbnail(
      frame: frame,
      rotationDegrees: frame.rotationDegrees,
      caption: 'LIVE ${frames.count}, ${isFront ? 'front' : 'back'}',
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, frames]),
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [for (final frame in frames.value.values) _thumbnail(frame)],
    ),
  );
}
