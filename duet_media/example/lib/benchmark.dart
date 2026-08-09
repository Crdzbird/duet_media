import 'dart:async';
import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';

/// Scripted benchmark (roadmap P0.3): runs fixed scenarios against the raw
/// facade and dumps a machine-readable report to the log (`DUET_BENCH|`
/// lines), which `baselines/*.md` is written from.
///
/// Drives [media] directly with its own init/dispose, so the caller must be
/// fully idle — a controller-owned session would be torn down under it.
/// Each `startFrameAnalysis` creates fresh analyzers, so the counters are
/// per-scenario. Leaves the session disposed.
Future<void> runBenchmark({
  required DuetMedia media,
  required DuetDeviceCapabilities capabilities,
  required Future<String> Function() modelFile,
  required void Function(String message) onStatus,
}) async {
  onStatus('Benchmark running…');
  final b = StringBuffer();
  final back = capabilities.cameras.firstWhere(
    (c) => c.lensDirection == DuetLensDirection.back,
    orElse: () => capabilities.cameras.first,
  );
  final front = capabilities.cameras
      .where((c) => c.lensDirection == DuetLensDirection.front)
      .firstOrNull;
  String? model;
  try {
    model = await modelFile();
  } on Exception catch (e) {
    b.writeln('model_unavailable: $e');
  }

  // Process CPU seconds from /proc/self/stat (utime+stime, USER_HZ=100).
  // Divided by wall time this gives "cores busy", the closest thing to a
  // power reading available without instrumentation — and the number that
  // actually tracks how hot the device gets.
  double? cpuSeconds() {
    try {
      final fields = File('/proc/self/stat').readAsStringSync().split(' ');
      // Fields 14/15 (1-based) are utime/stime, after the comm field which
      // may itself contain spaces — index from the closing paren instead.
      final commEnd = fields.indexWhere((f) => f.endsWith(')'));
      final after = fields.sublist(commEnd + 1);
      final utime = int.parse(after[11]);
      final stime = int.parse(after[12]);
      return (utime + stime) / 100.0;
    } on Exception {
      return null;
    }
  }

  Future<void> sample(String name) async {
    final cpu0 = cpuSeconds();
    final t0 = DateTime.now();
    await Future<void>.delayed(const Duration(seconds: 10));
    final cpu1 = cpuSeconds();
    final wall = DateTime.now().difference(t0).inMilliseconds / 1000.0;
    final cores = (cpu0 != null && cpu1 != null && wall > 0)
        ? ((cpu1 - cpu0) / wall).toStringAsFixed(2)
        : '-';
    b.writeln('$name cpu_cores=$cores');
    for (final s in await media.getPerfStats()) {
      b.writeln(
        '$name cam=${s.cameraId} '
        'fps=${s.analyzedFps.toStringAsFixed(1)} '
        'drop=${(s.droppedRatio * 100).toStringAsFixed(1)}% '
        'copy=${s.stagingCopyUs.toStringAsFixed(0)}us '
        'analyze=${s.nativeAnalysisUs.toStringAsFixed(0)}us '
        'n=${s.analyzedFrames} dg=${s.activeDelegate ?? '-'} '
        'skip=${s.effectiveSkipFrames ?? '-'}',
      );
    }
  }

  Future<int> timed(Future<void> Function() op) async {
    final t0 = DateTime.now();
    await op();
    return DateTime.now().difference(t0).inMilliseconds;
  }

  try {
    final initMs = await timed(
      () async => media.initialize(
        mode: SingleCameraMode(cameraId: back.id),
      ),
    );
    b
      ..writeln('init_single_ms=$initMs')
      ..writeln('start_preview_ms=${await timed(media.startPreview)}');
    await media.startFrameAnalysis(
      const DuetFrameAnalysisConfig(
        skipFrames: 1,
        enableHumanDetection: true,
      ),
    );
    await sample('motion_human_skip1');
    await media.stopFrameAnalysis();
    if (model != null) {
      final m = model;
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig(modelPath: m, skipFrames: 1),
      );
      await sample('model_skip1');
      await media.stopFrameAnalysis();
      // Motion-gated inference (P5.1): identical scene, back to back
      // with the ungated `model_skip1` above. On a still scene the
      // gated run should collapse cpu_cores toward the motion-only
      // floor; point the camera at something static for this to mean
      // anything.
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig(
          modelPath: m,
          skipFrames: 1,
          modelOnMotionOnly: true,
        ),
      );
      await sample('model_gated_static');
      await media.stopFrameAnalysis();
      // Power profiles (P5.2): the same scene through each preset.
      // `model_skip1` above is effectively the performance profile
      // (every frame, no cap), so these three lines are the whole
      // responsiveness/heat trade in one comparison.
      for (final profile in [DuetPowerProfile.eco, DuetPowerProfile.balanced]) {
        await media.startFrameAnalysis(
          DuetFrameAnalysisConfig.forProfile(profile, modelPath: m),
        );
        await sample('model_profile_${profile.name}');
        await media.stopFrameAnalysis();
      }
      // Delegate A/B (P2.2): the auto ladder above vs each pinned rung,
      // same scene, so `dg=` + `analyze=` decide the ladder order.
      for (final delegate in ['nnapi', 'xnnpack', 'cpu']) {
        await media.startFrameAnalysis(
          DuetFrameAnalysisConfig(
            modelPath: m,
            skipFrames: 1,
            preferredDelegate: delegate,
          ),
        );
        await sample('model_skip1_$delegate');
        await media.stopFrameAnalysis();
      }
      // Thread sweep (P3.6): the same scenario at each inference thread
      // cap. `cpu_cores` is the number that matters for heat; `analyze`
      // shows what latency the reduction costs.
      for (final threads in [0, 4, 3, 2, 1]) {
        await media.startFrameAnalysis(
          DuetFrameAnalysisConfig(
            modelPath: m,
            skipFrames: 1,
            analysisThreads: threads == 0 ? null : threads,
          ),
        );
        await sample('model_threads_${threads == 0 ? 'auto' : threads}');
        await media.stopFrameAnalysis();
      }
      // Adaptive cadence (P2.4): floor 1, target 30% busy — watch `skip=`
      // settle above 1 while fps drops accordingly.
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig(
          modelPath: m,
          skipFrames: 1,
          analysisLoadTarget: 0.3,
        ),
      );
      await sample('model_adaptive_t30');
      await media.stopFrameAnalysis();
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig(modelPath: m, skipFrames: 1),
      );
      await media.startStreaming();
      await sample('model_stream_skip1');
      await media.stopStreaming();
      await media.stopFrameAnalysis();
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig(modelPath: m, skipFrames: 1),
      );
      await media.startRecording();
      await sample('model_record_skip1');
      await media.stopRecording();
      await media.stopFrameAnalysis();
    }
    // Recording-engine A/B (P3.4 spike): a 5 s clip per engine at the
    // same bitrate — comparable size, stop latency (stop call ->
    // videoFileReady) and thumbnail presence per engine.
    for (final engine in DuetRecordingEngine.values) {
      final ready = Completer<VideoFileReady>();
      final sub = media.captureEventStream.listen((e) {
        if (e is VideoFileReady && !ready.isCompleted) ready.complete(e);
      });
      try {
        await media.startRecording(
          videoBitrate: 4000000,
          audioEnabled: false,
          engine: engine,
        );
        await Future<void>.delayed(const Duration(seconds: 5));
        final stopT0 = DateTime.now();
        await media.stopRecording();
        final event = await ready.future.timeout(const Duration(seconds: 10));
        final stopMs = DateTime.now().difference(stopT0).inMilliseconds;
        final bytes = File(event.filePath).lengthSync();
        b.writeln(
          'rec_engine=${engine.name} bytes=$bytes '
          'stopLatencyMs=$stopMs thumb=${event.thumbnailPath != null}',
        );
      } on Exception catch (e) {
        b.writeln('rec_engine=${engine.name} ERROR: $e');
      } finally {
        await sub.cancel();
      }
    }
    // Timelapse (F3.2): 8 s of wall time at 8x per engine — a valid
    // clip should finalize at ~1 s (durationMs appears in logcat via
    // the thumbnail step's diagnostic).
    for (final engine in DuetRecordingEngine.values) {
      final ready = Completer<VideoFileReady>();
      final sub = media.captureEventStream.listen((e) {
        if (e is VideoFileReady && !ready.isCompleted) ready.complete(e);
      });
      try {
        await media.startRecording(
          videoBitrate: 4000000,
          engine: engine,
          timelapseSpeed: 8,
        );
        await Future<void>.delayed(const Duration(seconds: 8));
        await media.stopRecording();
        final event = await ready.future.timeout(const Duration(seconds: 10));
        final bytes = File(event.filePath).lengthSync();
        b.writeln(
          'rec_timelapse8x_${engine.name} bytes=$bytes '
          'thumb=${event.thumbnailPath != null}',
        );
      } on Exception catch (e) {
        b.writeln('rec_timelapse8x_${engine.name} ERROR: $e');
      } finally {
        await sub.cancel();
      }
    }
    if (front != null) {
      b
        ..writeln(
          'switch_to_front_ms='
          '${await timed(() => media.switchCamera(front.id))}',
        )
        ..writeln(
          'switch_to_back_ms='
          '${await timed(() => media.switchCamera(back.id))}',
        );
    }
    await media.stopPreview();
    await media.dispose();
    if (capabilities.supportsDualCamera && front != null && model != null) {
      final m = model;
      b.writeln(
        'init_dual_ms=${await timed(() async => media.initialize(
          mode: DualCameraMode(
            frontCameraId: front.id,
            backCameraId: back.id,
          ),
          primaryResolution: const DuetResolutionConfig(
            preset: DuetResolutionPreset.hd720,
          ),
          secondaryResolution: const DuetResolutionConfig(
            preset: DuetResolutionPreset.hd720,
          ),
        ))}',
      );
      await media.startPreview();
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig(
          modelPath: m,
          skipFrames: 1,
          camera: DuetDetectionCamera.both,
        ),
      );
      await sample('dual_model_both_skip1');
      await media.stopFrameAnalysis();
      // Composited dual recording (F3.1): 6 s PiP clip — ONE file, one
      // videoFileReady; the thumbnail preview shows the layout.
      {
        final ready = Completer<VideoFileReady>();
        final sub = media.captureEventStream.listen((e) {
          if (e is VideoFileReady && !ready.isCompleted) ready.complete(e);
        });
        try {
          await media.startRecording(
            videoBitrate: 6000000,
            audioEnabled: false,
            composite: const DuetCompositeConfig(),
          );
          await Future<void>.delayed(const Duration(seconds: 6));
          await media.stopRecording();
          final event = await ready.future.timeout(
            const Duration(seconds: 10),
          );
          final bytes = File(event.filePath).lengthSync();
          b.writeln(
            'rec_composite_pip bytes=$bytes '
            'thumb=${event.thumbnailPath != null}',
          );
        } on Exception catch (e) {
          b.writeln('rec_composite_pip ERROR: $e');
        } finally {
          await sub.cancel();
        }
      }
      await media.stopPreview();
      await media.dispose();
    }
  } on Exception catch (e) {
    b.writeln('ERROR: $e');
  }
  debugPrint('==DUET_BENCH_START==');
  for (final line in b.toString().split('\n')) {
    debugPrint('DUET_BENCH| $line');
  }
  debugPrint('==DUET_BENCH_END==');
  onStatus('Benchmark done — report in logcat');
}
