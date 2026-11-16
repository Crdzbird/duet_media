/// Measures the live frame stream at several sizes, side by side with frame
/// analysis and a recording, on one camera session.
///
/// For each case it streams for a fixed window while motion analysis and a
/// recording run, then prints one `LIVE_RESULT` line with the delivered
/// size, the camera output it was cut from, the stream frame rate and
/// drops, and the analysis frame rate and drops. A first case runs
/// analysis and recording with no stream, as the reference. A last case
/// changes the size of a running stream.
///
/// It needs a camera; on an Android emulator set `hw.camera.back=emulated`.
/// On the iOS simulator, which has no camera, it reports itself skipped.
/// Grant the camera and microphone permissions while it runs (as
/// tools/hardware_smoke.sh does) and run:
///
/// ```sh
/// flutter test integration_test/live_frame_size_test.dart -d DEVICE_ID
/// ```
///
/// Each recording is also copied to the gallery album
/// `duet_live_frame_test` (Movies/duet_live_frame_test on Android), which
/// outlives the test app, so its frame rate can be read afterwards; each
/// `LIVE_RESULT` line names its file.
library;

import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _window = Duration(seconds: 8);
const _warmUp = Duration(seconds: 2);
const _streamFps = 15;

typedef _Case = ({String name, DuetLiveFrameSettings? live, bool stream});

DuetLiveFrameSettings _box(int width, int height) => DuetLiveFrameSettings(
  size: DuetLiveFrameSize.bounds(width: width, height: height),
);

final _cases = <_Case>[
  (name: 'analysis only', live: null, stream: false),
  (name: 'unset (original)', live: null, stream: true),
  (name: 'box 320x240', live: _box(320, 240), stream: true),
  (name: 'box 640x480', live: _box(640, 480), stream: true),
  (name: 'box 1280x720', live: _box(1280, 720), stream: true),
  (
    name: '16:9 long edge 1280',
    live: const DuetLiveFrameSettings(
      size: DuetLiveFrameSize.longEdge(1280),
      aspectRatio: DuetLiveAspectRatio.sixteenByNine,
    ),
    stream: true,
  ),
  (
    name: '1:1 long edge 720',
    live: const DuetLiveFrameSettings(
      size: DuetLiveFrameSize.longEdge(720),
      aspectRatio: DuetLiveAspectRatio.square,
    ),
    stream: true,
  ),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late DuetMedia media;
  var cameraless = false;

  setUpAll(() async {
    media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();
    cameraless = caps.cameras.isEmpty && _isIosSimulator;
    if (cameraless) {
      debugPrint('LIVE_RESULT|skipped|the iOS simulator has no camera');
      return;
    }
    expect(caps.cameras, isNotEmpty, reason: 'needs a camera');
    final camera = caps.backCamera ?? caps.cameras.first;
    await media.initialize(
      mode: SingleCameraMode(cameraId: camera.id),
      primaryResolution: const DuetResolutionConfig(
        preset: DuetResolutionPreset.hd720,
      ),
    );
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(const Duration(seconds: 15));
  });

  tearDownAll(() => media.dispose());

  for (final c in _cases) {
    testWidgets('live frames: ${c.name}', (tester) async {
      if (cameraless) return;
      final result = await _measure(media, c);
      debugPrint('LIVE_RESULT|${c.name}|$result');
      if (!c.stream) return;
      expect(result.frames, greaterThan(5), reason: 'too few live frames');
      expect(result.sizes, hasLength(1), reason: 'one size per setting');
      final live = c.live;
      if (live == null) return;
      final (width, height) = result.sizes.single;
      final box = live.size;
      expect(width, lessThanOrEqualTo(box.maxWidth ?? box.longEdge!));
      expect(height, lessThanOrEqualTo(box.maxHeight ?? box.longEdge!));
      final ratio = live.aspectRatio.widthOverHeight;
      if (ratio != null) expect(width / height, closeTo(ratio, 0.02));
    });
  }

  testWidgets('live frames: change size while streaming', (tester) async {
    if (cameraless) return;
    final sizes = <(int, int)>[];
    final sub = media.streamFrameStream.listen(
      (f) => sizes.add((f.width, f.height)),
    );
    await media.startStreaming(
      DuetStreamConfig(fps: _streamFps, live: _box(320, 240)),
    );
    await Future<void>.delayed(const Duration(seconds: 3));
    final before = sizes.length;
    await media.startStreaming(
      const DuetStreamConfig(
        fps: _streamFps,
        live: DuetLiveFrameSettings(
          size: DuetLiveFrameSize.longEdge(1280),
          aspectRatio: DuetLiveAspectRatio.sixteenByNine,
        ),
      ),
    );
    await Future<void>.delayed(const Duration(seconds: 3));
    await media.stopStreaming();
    await sub.cancel();
    debugPrint(
      'LIVE_RESULT|runtime change|sizes=${sizes.toSet()} '
      'before=$before after=${sizes.length - before}',
    );
    expect(sizes.take(before).toSet(), hasLength(1));
    expect(sizes.skip(before).last, isNot(sizes.first));
  });
}

/// The iOS simulator has no camera, so there the test only proves the app
/// and plugin build and start; everywhere else a missing camera fails.
/// The test app sees an empty environment, so this reads the simulator's
/// marker in its own file paths instead.
bool get _isIosSimulator =>
    Platform.isIOS && Directory.systemTemp.path.contains('CoreSimulator');

Future<_Result> _measure(DuetMedia media, _Case c) async {
  final frames = <DuetStreamFrame>[];
  var analyzed = 0;
  final analysisSub = media.analysisStream.listen((_) => analyzed++);
  final frameSub = media.streamFrameStream.listen(frames.add);
  final video = media.captureEventStream
      .where((e) => e is VideoFileReady)
      .cast<VideoFileReady>()
      .first;

  await media.startFrameAnalysis();
  if (c.stream) {
    await media.startStreaming(
      DuetStreamConfig(fps: _streamFps, live: c.live),
    );
  }
  await media.startRecording();
  await Future<void>.delayed(_warmUp);

  final startFrames = frames.length;
  final startAnalyzed = analyzed;
  final startDropped = frames.isEmpty ? 0 : frames.last.droppedFrames;
  final perfBefore = await media.getPerfStats();
  await Future<void>.delayed(_window);
  final perfAfter = await media.getPerfStats();
  final window = frames.sublist(startFrames);
  final analyzedInWindow = analyzed - startAnalyzed;

  await media.stopRecording();
  final file = await video.timeout(const Duration(seconds: 15));
  await media.saveToGallery(file.filePath, album: 'duet_live_frame_test');
  if (c.stream) await media.stopStreaming();
  await media.stopFrameAnalysis();
  await analysisSub.cancel();
  await frameSub.cancel();

  final seconds = _window.inMilliseconds / 1000;
  final droppedBefore = perfBefore.isEmpty ? 0 : perfBefore.first.droppedFrames;
  final droppedAfter = perfAfter.isEmpty ? 0 : perfAfter.first.droppedFrames;
  return _Result(
    frames: window.length,
    sizes: window.map((f) => (f.width, f.height)).toSet(),
    sources: window.map((f) => (f.sourceWidth, f.sourceHeight)).toSet(),
    streamFps: window.length / seconds,
    streamDrops: window.isEmpty ? 0 : window.last.droppedFrames - startDropped,
    meanJpegBytes: window.isEmpty
        ? 0
        : window.map((f) => f.jpegBytes.length).reduce((a, b) => a + b) ~/
              window.length,
    analysisFps: analyzedInWindow / seconds,
    analysisDrops: droppedAfter - droppedBefore,
    nativeAnalysisUs: perfAfter.isEmpty ? 0 : perfAfter.first.nativeAnalysisUs,
    stagingCopyUs: perfAfter.isEmpty ? 0 : perfAfter.first.stagingCopyUs,
    videoPath: file.filePath,
  );
}

final class _Result {
  const _Result({
    required this.frames,
    required this.sizes,
    required this.sources,
    required this.streamFps,
    required this.streamDrops,
    required this.meanJpegBytes,
    required this.analysisFps,
    required this.analysisDrops,
    required this.nativeAnalysisUs,
    required this.stagingCopyUs,
    required this.videoPath,
  });

  final int frames;
  final Set<(int, int)> sizes;
  final Set<(int?, int?)> sources;
  final double streamFps;
  final int streamDrops;
  final int meanJpegBytes;
  final double analysisFps;
  final int analysisDrops;
  final double nativeAnalysisUs;
  final double stagingCopyUs;
  final String videoPath;

  @override
  String toString() =>
      'delivered=${sizes.join(',')} source=${sources.join(',')} '
      'streamFps=${streamFps.toStringAsFixed(1)} streamDrops=$streamDrops '
      'jpegBytes=$meanJpegBytes '
      'analysisFps=${analysisFps.toStringAsFixed(1)} '
      'analysisDrops=$analysisDrops '
      'analysisUs=${nativeAnalysisUs.toStringAsFixed(0)} '
      'copyUs=${stagingCopyUs.toStringAsFixed(0)} '
      'video=$videoPath';
}
