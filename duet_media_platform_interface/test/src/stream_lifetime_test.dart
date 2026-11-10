import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/minimal_host_api.dart';

const _captureChannel =
    'dev.flutter.pigeon.duet_media_platform_interface.DuetMediaFlutterApi'
    '.onCaptureEvent';

Future<void> _sendPhoto(String path) => TestDefaultBinaryMessengerBinding
    .instance
    .defaultBinaryMessenger
    .handlePlatformMessage(
      _captureChannel,
      DuetMediaFlutterApi.pigeonChannelCodec.encodeMessage(<Object?>[
        ApiCaptureEvent(
          type: 'photoCaptured',
          filePath: path,
          cameraId: '0',
        ),
      ]),
      (_) {},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const mode = SingleCameraMode(cameraId: '0');
  const idle = DuetFrameAnalysisConfig(suspendWhenIdle: true);
  late MinimalHostApi host;
  late MethodChannelDuetMedia platform;

  setUp(() {
    host = MinimalHostApi();
    platform = MethodChannelDuetMedia(hostApi: host);
  });

  test('a listener survives a dispose and initialize cycle', () async {
    final events = <DuetCaptureEvent>[];
    final states = <DuetRecordingState>[];
    final eventSub = platform.captureEventStream.listen(events.add);
    final stateSub = platform.stateStream.listen(states.add);
    addTearDown(eventSub.cancel);
    addTearDown(stateSub.cancel);

    await platform.initialize(mode: mode);
    await platform.dispose();
    await platform.initialize(mode: mode);
    await _sendPhoto('/p.jpg');
    await pumpEventQueue();

    expect(events, [const PhotoCaptured(filePath: '/p.jpg', cameraId: '0')]);
    expect(states.last, isA<DuetInitialized>());
  });

  test('config equality covers the power and idle fields', () {
    const base = DuetFrameAnalysisConfig();
    const variants = [
      DuetFrameAnalysisConfig(analysisThreads: 1),
      DuetFrameAnalysisConfig(modelOnMotionOnly: true),
      DuetFrameAnalysisConfig(modelKeepAlive: Duration(seconds: 1)),
      DuetFrameAnalysisConfig(powerProfile: DuetPowerProfile.eco),
      DuetFrameAnalysisConfig(
        analysisDutyCycle: DuetAnalysisDutyCycle(
          on: Duration(seconds: 2),
          off: Duration(seconds: 8),
        ),
      ),
      idle,
    ];

    expect(variants.where((variant) => variant == base), isEmpty);
  });

  test('stopFrameAnalysis ends idle suspension', () async {
    await platform.startFrameAnalysis(idle);
    final subscription = platform.analysisStream.listen((_) {});
    await platform.stopFrameAnalysis();
    await subscription.cancel();

    expect(host.suspendCalls, [true, false]);
  });

  /// An unhandled error in the zone fails a flutter_test test, so a clean
  /// finish is what proves the rejection was contained.
  test('a rejected suspend is contained and retried', () async {
    host.suspendError = PlatformException(code: 'channel-error');
    await platform.startFrameAnalysis(idle);
    host.suspendError = null;

    final subscription = platform.analysisStream.listen((_) {});
    await subscription.cancel();

    expect(host.suspendCalls, [true, true]);
  });
}
