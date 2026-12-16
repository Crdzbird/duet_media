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

  /// The rotation that shows [frame] upright. A front camera turns with the
  /// display, a back camera against it.
  int _uprightRotation(DuetStreamFrame frame, {required bool isFront}) {
    final display = controller.value.deviceRotationDegrees;
    return (frame.rotationDegrees + (isFront ? display : -display)) % 360;
  }

  Widget _thumbnail(DuetStreamFrame frame) {
    final front = controller.value.capabilities?.frontCamera;
    final isFront = front != null && frame.cameraId == front.id;
    return StreamThumbnail(
      frame: frame,
      rotationDegrees: _uprightRotation(frame, isFront: isFront),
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
