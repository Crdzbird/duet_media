import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Times the operations a user waits for and prints one line per operation:
///
/// ```text
/// LATENCY|stop_gap median=120 all=[118, 120, 131]
/// ```
///
/// A gap is the longest time without a live frame around the operation, so it
/// is how long the picture stands still. Every value is in milliseconds. Use it
/// to compare two builds on the same device:
///
///     tools/device_tests.sh -d emulator-5580 latency_test
const _rounds = 5;

/// Holds the copies this test saves, for `tools/device_tests.sh` to delete.
const _album = 'duet_media_latency';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final samples = <String, List<int>>{};
  void add(String name, int ms) => samples.putIfAbsent(name, () => []).add(ms);

  Future<int> timed(Future<void> Function() work) async {
    final watch = Stopwatch()..start();
    await work();
    return watch.elapsedMilliseconds;
  }

  testWidgets('latency', (tester) async {
    final media = DuetMedia();
    addTearDown(media.dispose);
    final caps = await media.queryDeviceCapabilities();
    final back = caps.cameras.firstWhere(
      (c) => c.lensDirection == DuetLensDirection.back,
      orElse: () => caps.cameras.first,
    );
    final front = caps.cameras
        .where((c) => c.lensDirection == DuetLensDirection.front)
        .firstOrNull;

    final clock = Stopwatch()..start();
    final frames = <int>[];
    final sub = media.streamFrameStream.listen(
      (_) => frames.add(clock.elapsedMilliseconds),
    );
    addTearDown(sub.cancel);

    Future<int> gapAround(Future<void> Function() work) async {
      final from = frames.length - 1;
      await work();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      var longest = 0;
      for (var i = from < 0 ? 1 : from + 1; i < frames.length; i++) {
        final gap = frames[i] - frames[i - 1];
        if (gap > longest) longest = gap;
      }
      return longest;
    }

    const live = DuetStreamConfig(fps: 30, camera: DuetDetectionCamera.both);
    Future<void> open() async {
      await media.initialize(mode: SingleCameraMode(cameraId: back.id));
      final previewing = media.stateStream.firstWhere(
        (s) => s is DuetPreviewing,
      );
      await media.startPreview();
      await previewing.timeout(const Duration(seconds: 20));
    }

    for (var round = 0; round < _rounds; round++) {
      add('open', await timed(open));
      add(
        'first_frame',
        await timed(() async {
          final first = media.streamFrameStream.first;
          await media.startStreaming(live);
          await first.timeout(const Duration(seconds: 10));
        }),
      );
      await Future<void>.delayed(const Duration(seconds: 1));

      add('photo', await timed(media.takePicture));
      add('start_gap', await gapAround(media.startRecording));
      await Future<void>.delayed(const Duration(seconds: 2));
      late VideoFileReady file;
      add(
        'stop_gap',
        await gapAround(() async {
          final watch = Stopwatch()..start();
          file = await media.stopRecordingAndAwaitFile();
          add('stop_to_file', watch.elapsedMilliseconds);
        }),
      );

      final large = File('${file.filePath}.large.mp4');
      final clip = File(file.filePath).readAsBytesSync();
      large.openSync(mode: FileMode.write)
        ..writeFromSync(clip)
        ..truncateSync(200 * 1024 * 1024)
        ..closeSync();
      final saving = media.saveToGallery(large.path, album: _album);
      add('photo_during_save', await timed(media.takePicture));
      add('save', await timed(() => saving));
      large.deleteSync();

      if (front != null) {
        await media.startFrameAnalysis(
          const DuetFrameAnalysisConfig(
            skipFrames: 1,
            camera: DuetDetectionCamera.both,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
        add(
          'switch_with_analysis',
          await timed(() => media.switchCamera(front.id)),
        );
        add('switch_plain', await timed(() => media.switchCamera(back.id)));
      }
      add('dispose', await timed(media.dispose));
    }

    for (final entry in samples.entries) {
      final sorted = [...entry.value]..sort();
      debugPrint(
        'LATENCY|${entry.key} median=${sorted[sorted.length ~/ 2]} '
        'all=${entry.value}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
