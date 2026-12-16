import 'package:duet_media/duet_media.dart';
import 'package:material_ui/material_ui.dart';

/// The newest frame of one stream, with a caption that counts the frames.
final class StreamThumbnail extends StatelessWidget {
  const factory StreamThumbnail({
    required DuetStreamFrame frame,
    required int rotationDegrees,
    required String caption,
    Key? key,
  }) = StreamThumbnail._;

  const StreamThumbnail._({
    required this.frame,
    required this.rotationDegrees,
    required this.caption,
    super.key,
  });

  final DuetStreamFrame frame;
  final int rotationDegrees;
  final String caption;

  @override
  Widget build(BuildContext context) => Container(
    width: 120,
    height: 140,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      border: Border.all(color: Colors.greenAccent),
      borderRadius: BorderRadius.circular(4),
      color: Colors.black87,
    ),
    child: Column(
      children: [
        Expanded(
          child: RotatedBox(
            quarterTurns: rotationDegrees ~/ 90,
            child: Image.memory(
              frame.jpegBytes,
              fit: BoxFit.contain,
              gaplessPlayback: true,
            ),
          ),
        ),
        Container(
          color: Colors.black54,
          padding: const EdgeInsets.symmetric(vertical: 2),
          alignment: Alignment.center,
          child: Text(
            caption,
            style: const TextStyle(fontSize: 10, color: Colors.greenAccent),
          ),
        ),
      ],
    ),
  );
}
