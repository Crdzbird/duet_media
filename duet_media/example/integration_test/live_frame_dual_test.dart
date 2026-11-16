/// Hardware check of configurable live frames in dual camera mode: both
/// cameras stream at the requested shape while analysis and a recording
/// run, the stream grows while the recording is live, and nothing reports
/// an error. Skipped on devices that cannot run two cameras at once.
/// Analysis, then a live stream, then a recording with no pause swaps each
/// camera's YUV output and reconfigures twice in a row. Before a swapped
/// output was kept open until the next session configured, that crashed
/// the camera HAL of a Pixel 11 Pro XL. Grant the camera permission while
/// it runs, as tools/hardware_smoke.sh does.
library;

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _settle = Duration(seconds: 15);
const _window = Duration(seconds: 6);

const _wide = DuetLiveFrameSettings(
  size: DuetLiveFrameSize.longEdge(1280),
  aspectRatio: DuetLiveAspectRatio.sixteenByNine,
);

const _small = DuetLiveFrameSettings(
  size: DuetLiveFrameSize.bounds(width: 640, height: 480),
);

DuetStreamConfig _config(DuetLiveFrameSettings live) =>
    DuetStreamConfig(fps: 10, camera: DuetDetectionCamera.both, live: live);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('both cameras stream live frames while recording', (
    tester,
  ) async {
    final media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();
    final front = caps.frontCamera;
    final back = caps.backCamera;
    if (!caps.supportsDualCamera || front == null || back == null) {
      debugPrint('LIVE_DUAL|skipped|no concurrent front and back camera');
      return;
    }
    final errors = <CaptureError>[];
    final frames = <DuetStreamFrame>[];
    final errorSub = media.errorStream.listen(errors.add);
    final frameSub = media.streamFrameStream.listen(frames.add);
    addTearDown(errorSub.cancel);
    addTearDown(frameSub.cancel);

    await media.initialize(
      mode: DualCameraMode(frontCameraId: front.id, backCameraId: back.id),
    );
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(_settle);

    await media.startFrameAnalysis();
    await media.startStreaming(_config(_small));
    await media.startRecording(audioEnabled: false);
    await Future<void>.delayed(_window);
    final small = List.of(frames);
    frames.clear();

    await media.startStreaming(_config(_wide));
    await Future<void>.delayed(_window);
    final wide = frames.skip(frames.length ~/ 2).toList();
    final files = await media.stopRecordingAndAwaitFiles(
      count: 2,
      timeout: _settle,
    );
    await media.stopStreaming();
    await media.stopFrameAnalysis();
    await media.dispose();

    String sizes(List<DuetStreamFrame> list) => list
        .map(
          (f) =>
              '${f.cameraId}:${f.width}x${f.height}'
              '<${f.sourceWidth}x${f.sourceHeight}',
        )
        .toSet()
        .join(',');
    debugPrint('LIVE_DUAL|small=${sizes(small)} n=${small.length}');
    debugPrint('LIVE_DUAL|wide=${sizes(wide)} n=${wide.length}');

    expect(errors.map((e) => '${e.code}: ${e.message}'), isEmpty);
    expect(files, hasLength(2));
    expect(wide.map((f) => f.cameraId).toSet(), {front.id, back.id});
    expect(small.map((f) => f.cameraId).toSet(), {front.id, back.id});
    expect(wide.every((f) => f.width <= 1280 && f.height <= 1280), isTrue);
    expect(
      wide.every((f) => (f.width / f.height - 16 / 9).abs() < 0.02),
      isTrue,
    );
    expect(small.every((f) => f.width <= 640 && f.height <= 480), isTrue);
  });
}
