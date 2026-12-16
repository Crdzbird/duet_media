import 'dart:io';

import 'package:duet_media_example/benchmark/benchmark_session.dart';

/// Records for [length] and reports the size of the file and whether it has
/// a thumbnail. With [showStopLatency] it also reports how long the file
/// took after the stop. A failure is reported and does not end the
/// benchmark.
Future<void> recordClip(
  BenchmarkSession session, {
  required String name,
  required Duration length,
  required Future<void> Function() start,
  bool showStopLatency = false,
}) async {
  final report = session.report;
  try {
    await start();
    await Future<void>.delayed(length);
    final stopped = DateTime.now();
    final file = await session.media.stopRecordingAndAwaitFile();
    final latency = DateTime.now().difference(stopped).inMilliseconds;
    final bytes = File(file.filePath).lengthSync();
    final stop = showStopLatency ? 'stopLatencyMs=$latency ' : '';
    report.add('$name bytes=$bytes ${stop}thumb=${file.thumbnailPath != null}');
  } on Exception catch (error) {
    report.add('$name ERROR: $error');
  }
}
