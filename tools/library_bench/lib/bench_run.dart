import 'package:flutter/foundation.dart';
import 'package:library_bench/camera_under_test.dart';
import 'package:library_bench/preview_probe.dart';
import 'package:library_bench/process_usage.dart';
import 'package:library_bench/video_file.dart';

/// Does the same things with every library and prints one line per value:
///
/// ```text
/// BENCH|open_to_picture|412
/// ```
final class BenchRun {
  /// Measures [camera], whose preview is under [probe]. [show] puts the preview
  /// on the screen or takes it away.
  const factory BenchRun({
    required CameraUnderTest camera,
    required PreviewProbe probe,
    required void Function({required bool visible}) show,
  }) = BenchRun._;

  const BenchRun._({
    required this.camera,
    required this.probe,
    required this.show,
  });

  final CameraUnderTest camera;
  final PreviewProbe probe;
  final void Function({required bool visible}) show;

  static const _rounds = 8;
  static const _settle = Duration(seconds: 2);

  /// Runs all rounds. The first one is a warm-up and is not printed.
  Future<void> run() async {
    for (var round = 0; round < _rounds; round++) {
      await _round(isWarmUp: round == 0);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    debugPrint('BENCH|done|0');
  }

  Future<void> _round({required bool isWarmUp}) async {
    void report(String name, int value) {
      if (!isWarmUp) debugPrint('BENCH|$name|$value');
    }

    Future<void> time(String name, Future<void> Function() work) async {
      final watch = Stopwatch()..start();
      await work();
      report(name, watch.elapsedMilliseconds);
    }

    await time('open_to_picture', () async {
      show(visible: true);
      await camera.open();
      await probe.waitForPicture();
    });
    await Future<void>.delayed(_settle);
    report('cpu_percent', await ProcessUsage.cpuPercent(_settle * 2));
    report('memory_mb', ProcessUsage.memoryMb());
    await time('photo', () async {
      final photo = await camera.takePhoto();
      report('photo_kb', photo.length ~/ 1024);
    });
    if (camera.recordsVideo) await _video(time, report);
    final before = await probe.read();
    await time('switch_to_picture', () async {
      await camera.switchToFront();
      await probe.waitForChange(before);
    });
    await time('close', camera.close);
    show(visible: false);
  }

  Future<void> _video(
    Future<void> Function(String name, Future<void> Function() work) time,
    void Function(String name, int value) report,
  ) async {
    await camera.prepareVideo();
    await Future<void>.delayed(_settle);
    final wanted = Stopwatch()..start();
    await time('start_video', camera.startVideo);
    await Future<void>.delayed(_settle * 2);
    wanted.stop();
    late final String path;
    await time('stop_to_file', () async => path = await camera.stopVideo());
    final recorded = await VideoFile(path).readDuration();
    report('video_missing', (wanted.elapsed - recorded).inMilliseconds);
    debugPrint('BENCH_FILE|$path');
    await Future<void>.delayed(_settle);
  }
}
