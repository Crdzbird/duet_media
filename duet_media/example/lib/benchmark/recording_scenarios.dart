import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/benchmark/benchmark_session.dart';
import 'package:duet_media_example/benchmark/record_clip.dart';

/// Compares the recording engines: a five second clip at the same bitrate,
/// then eight seconds at 8x, which should give a clip of about one second.
Future<void> runRecordingScenarios(BenchmarkSession session) async {
  for (final engine in DuetRecordingEngine.values) {
    await recordClip(
      session,
      name: 'rec_engine=${engine.name}',
      length: const Duration(seconds: 5),
      showStopLatency: true,
      start: () => session.media.startRecording(
        videoBitrate: 4000000,
        audioEnabled: false,
        engine: engine,
      ),
    );
  }
  for (final engine in DuetRecordingEngine.values) {
    await recordClip(
      session,
      name: 'rec_timelapse8x_${engine.name}',
      length: const Duration(seconds: 8),
      start: () => session.media.startRecording(
        videoBitrate: 4000000,
        engine: engine,
        timelapseSpeed: 8,
      ),
    );
  }
}
