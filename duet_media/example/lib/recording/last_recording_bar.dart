import 'dart:io';

import 'package:duet_media_example/recording/last_recording.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a picture of the newest recording, and saves it to the gallery.
final class LastRecordingBar extends StatelessWidget {
  const factory LastRecordingBar({required LastRecording recording, Key? key}) =
      LastRecordingBar._;

  const LastRecordingBar._({required this.recording, super.key});

  final LastRecording recording;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: recording,
    builder: (context, file, _) {
      final thumbnail = file?.thumbnailPath;
      if (thumbnail == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(
                File(thumbnail),
                key: ValueKey(thumbnail),
                height: 72,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Last recording poster frame',
                style: TextStyle(fontSize: 11, color: Colors.white54),
              ),
            ),
            IconButton(
              tooltip: 'Save to gallery',
              icon: const Icon(Icons.save_alt, size: 16),
              onPressed: recording.saveToGallery,
            ),
            IconButton(
              tooltip: 'Dismiss',
              icon: const Icon(Icons.close, size: 16),
              onPressed: recording.clear,
            ),
          ],
        ),
      );
    },
  );
}
