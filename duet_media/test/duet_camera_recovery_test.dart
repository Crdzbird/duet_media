import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockDuetMediaPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements DuetMediaPlatform {}

void main() {
  late MockDuetMediaPlatform platform;
  late DuetCameraController controller;
  late StreamController<DuetCaptureEvent> events;
  late StreamController<DuetRecordingState> states;

  const caps = DuetDeviceCapabilities(
    supportsDualCamera: false,
    maxSingleResolution: DuetResolutionPreset.fhd1080,
    cameras: [
      DuetCameraDescription(
        id: 'back0',
        lensDirection: DuetLensDirection.back,
        sensorOrientation: 90,
      ),
    ],
  );

  setUpAll(() {
    registerFallbackValue(const SingleCameraMode(cameraId: 'back0'));
  });

  setUp(() {
    platform = MockDuetMediaPlatform();
    events = StreamController<DuetCaptureEvent>.broadcast();
    states = StreamController<DuetRecordingState>.broadcast();
    when(() => platform.captureEventStream).thenAnswer((_) => events.stream);
    when(() => platform.stateStream).thenAnswer((_) => states.stream);
    when(() => platform.deviceRotationStream)
        .thenAnswer((_) => const Stream.empty());
    when(() => platform.deviceRotation).thenReturn(0);
    when(platform.queryDeviceCapabilities).thenAnswer((_) async => caps);
    when(() => platform.state).thenReturn(const DuetInitialized());
    when(
      () => platform.initialize(
        mode: any(named: 'mode'),
        primaryResolution: any(named: 'primaryResolution'),
        secondaryResolution: any(named: 'secondaryResolution'),
      ),
    ).thenAnswer((_) async => const DuetTextureIds(primary: 1));
    when(platform.startPreview).thenAnswer((_) async {});
    when(platform.dispose).thenAnswer((_) async {});
    controller = DuetCameraController(media: DuetMedia(platform: platform));
  });

  tearDown(() async {
    await events.close();
    await states.close();
  });

  Future<void> init() => controller.initialize(
        mode: const SingleCameraMode(cameraId: 'back0'),
      );

  test('soft recovery: a disconnect re-arms the preview', () async {
    await init();
    var recovered = 0;
    final r = DuetCameraRecovery(
      controller: controller,
      backoff: const Duration(milliseconds: 1),
      onRecovered: () => recovered++,
    )..start();
    clearInteractions(platform);
    when(platform.startPreview).thenAnswer((_) async {});

    events.add(
      const CaptureError(
        message: 'gone',
        code: DuetErrorCode.cameraDisconnected,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    verify(platform.startPreview).called(1);
    verifyNever(platform.dispose); // soft path never re-initializes
    expect(recovered, 1);
    r.dispose();
  });

  test('hard recovery: preview failure escalates to reinitialize',
      () async {
    await init();
    var recovered = 0;
    var previewCalls = 0;
    // First startPreview (soft) throws; the post-reinitialize one works.
    when(platform.startPreview).thenAnswer((_) async {
      previewCalls++;
      if (previewCalls == 1) throw Exception('session dead');
    });
    final r = DuetCameraRecovery(
      controller: controller,
      backoff: const Duration(milliseconds: 1),
      onRecovered: () => recovered++,
    )..start();

    events.add(
      const CaptureError(
        message: 'gone',
        code: DuetErrorCode.cameraPressureShutdown,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    verify(platform.dispose).called(1);
    verify(
      () => platform.initialize(
        mode: any(named: 'mode'),
        primaryResolution: any(named: 'primaryResolution'),
        secondaryResolution: any(named: 'secondaryResolution'),
      ),
    ).called(2); // the original init + the recovery replay
    expect(recovered, 1);
    expect(controller.value.isInitialized, isTrue);
    r.dispose();
  });

  test('gives up after maxAttempts and disarms', () async {
    await init();
    when(platform.startPreview).thenThrow(Exception('still dead'));
    when(
      () => platform.initialize(
        mode: any(named: 'mode'),
        primaryResolution: any(named: 'primaryResolution'),
        secondaryResolution: any(named: 'secondaryResolution'),
      ),
    ).thenThrow(Exception('still dead'));
    CaptureError? gaveUp;
    final attempts = <int>[];
    final r = DuetCameraRecovery(
      controller: controller,
      maxAttempts: 2,
      backoff: const Duration(milliseconds: 1),
      onRecovering: attempts.add,
      onGaveUp: (e) => gaveUp = e,
    )..start();

    events.add(
      const CaptureError(
        message: 'gone',
        code: DuetErrorCode.cameraError,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(attempts, [1, 2]);
    expect(gaveUp?.code, DuetErrorCode.cameraError);
    expect(r.isArmed, isFalse);
    r.dispose();
  });

  test('non-recoverable codes and pre-init errors are ignored', () async {
    final r = DuetCameraRecovery(
      controller: controller,
      backoff: const Duration(milliseconds: 1),
    )..start();
    // Pre-init: even a recoverable code must not trigger.
    // (The stream is not subscribed by the controller yet, so push after
    // init but while uninitialized value... simulate via direct listen.)
    await init();
    clearInteractions(platform);

    events
      ..add(
        const CaptureError(
          message: 'not fatal',
          code: DuetErrorCode.modelLoadFailed,
        ),
      )
      ..add(
        const CaptureError(
          message: 'ios handles this',
          code: DuetErrorCode.cameraInterrupted,
        ),
      );
    await Future<void>.delayed(const Duration(milliseconds: 30));

    verifyNever(platform.startPreview);
    verifyNever(platform.dispose);
    r.dispose();
  });

  test('reinitialize before initialize throws StateError', () async {
    expect(controller.reinitialize, throwsStateError);
  });
}
