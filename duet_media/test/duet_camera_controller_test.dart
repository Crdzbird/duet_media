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
  late StreamController<DuetRecordingState> states;
  late StreamController<DuetCaptureEvent> events;
  late StreamController<int> rotations;

  const caps = DuetDeviceCapabilities(
    supportsDualCamera: false,
    maxSingleResolution: DuetResolutionPreset.fhd1080,
    cameras: [
      DuetCameraDescription(
        id: 'back0',
        lensDirection: DuetLensDirection.back,
        sensorOrientation: 90,
      ),
      DuetCameraDescription(
        id: 'front1',
        lensDirection: DuetLensDirection.front,
        sensorOrientation: 270,
      ),
      // A SECOND front camera — the Galaxy Tab Active5 Pro's shape, and
      // the case `start(lens:)` alone cannot reach.
      DuetCameraDescription(
        id: 'front2',
        lensDirection: DuetLensDirection.front,
        sensorOrientation: 270,
      ),
    ],
  );
  const ids = DuetTextureIds(primary: 42);

  setUpAll(() {
    registerFallbackValue(const SingleCameraMode(cameraId: 'back0'));
    registerFallbackValue(const DuetFrameAnalysisConfig());
    registerFallbackValue(const DuetStreamConfig());
    registerFallbackValue(DuetFlashMode.off);
    registerFallbackValue(DuetFocusMode.auto);
    registerFallbackValue(DuetExposureMode.auto);
  });

  setUp(() {
    platform = MockDuetMediaPlatform();
    states = StreamController<DuetRecordingState>.broadcast();
    events = StreamController<DuetCaptureEvent>.broadcast();
    rotations = StreamController<int>.broadcast();

    when(() => platform.stateStream).thenAnswer((_) => states.stream);
    when(() => platform.captureEventStream).thenAnswer((_) => events.stream);
    when(
      () => platform.deviceRotationStream,
    ).thenAnswer((_) => rotations.stream);
    when(platform.queryDeviceCapabilities).thenAnswer((_) async => caps);
    when(() => platform.state).thenReturn(const DuetInitialized());
    when(
      () => platform.initialize(
        mode: any(named: 'mode'),
        primaryResolution: any(named: 'primaryResolution'),
        secondaryResolution: any(named: 'secondaryResolution'),
      ),
    ).thenAnswer((_) async => ids);
    when(platform.dispose).thenAnswer((_) async {});

    controller = DuetCameraController(media: DuetMedia(platform: platform));
  });

  tearDown(() async {
    await states.close();
    await events.close();
    await rotations.close();
  });

  Future<void> init() => controller.initialize(
    mode: const SingleCameraMode(cameraId: 'back0'),
  );

  group('start (N10)', () {
    setUp(() {
      when(platform.startPreview).thenAnswer((_) async {});
    });

    test('resolves the first camera facing the requested lens', () async {
      await controller.start();
      final captured =
          verify(
                () => platform.initialize(
                  mode: captureAny(named: 'mode'),
                  primaryResolution: any(named: 'primaryResolution'),
                  secondaryResolution: any(named: 'secondaryResolution'),
                ),
              ).captured.single
              as SingleCameraMode;
      expect(captured.cameraId, 'back0');
    });

    test('opens the SECOND front camera when given its id', () async {
      // Unreachable through `lens:`, which can only ever return front1.
      await controller.start(cameraId: 'front2');
      final captured =
          verify(
                () => platform.initialize(
                  mode: captureAny(named: 'mode'),
                  primaryResolution: any(named: 'primaryResolution'),
                  secondaryResolution: any(named: 'secondaryResolution'),
                ),
              ).captured.single
              as SingleCameraMode;
      expect(captured.cameraId, 'front2');
    });

    test(
      'an explicit id wins over lens rather than being re-resolved',
      () async {
        await controller.start(
          // `back` is the default, and stating it IS the assertion here:
          // the id must win over an explicitly requested, conflicting
          // lens.
          // ignore: avoid_redundant_argument_values
          lens: DuetLensDirection.back,
          cameraId: 'front2',
        );
        final captured =
            verify(
                  () => platform.initialize(
                    mode: captureAny(named: 'mode'),
                    primaryResolution: any(named: 'primaryResolution'),
                    secondaryResolution: any(named: 'secondaryResolution'),
                  ),
                ).captured.single
                as SingleCameraMode;
        expect(captured.cameraId, 'front2');
      },
    );

    test('an unknown id throws and lists what the device does have', () async {
      await expectLater(
        controller.start(cameraId: 'nope'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('nope'), contains('back0'), contains('front2')),
          ),
        ),
      );
      verifyNever(
        () => platform.initialize(
          mode: any(named: 'mode'),
          primaryResolution: any(named: 'primaryResolution'),
          secondaryResolution: any(named: 'secondaryResolution'),
        ),
      );
    });
  });

  group('initialize', () {
    test('populates capabilities, texture ids and the active camera', () async {
      await init();
      final value = controller.value;
      expect(value.isInitialized, isTrue);
      expect(value.textureIds, ids);
      expect(value.capabilities, caps);
      expect(value.activeCameraId, 'back0');
      expect(value.activeCamera?.lensDirection, DuetLensDirection.back);
      expect(value.state, const DuetInitialized());
    });

    test('records and rethrows initialization failures', () async {
      when(
        () => platform.initialize(
          mode: any(named: 'mode'),
          primaryResolution: any(named: 'primaryResolution'),
          secondaryResolution: any(named: 'secondaryResolution'),
        ),
      ).thenThrow(Exception('camera busy'));

      await expectLater(init(), throwsException);
      expect(controller.value.isInitialized, isFalse);
      expect(controller.value.lastError?.message, contains('camera busy'));
    });
  });

  group('native state mirroring', () {
    test(
      'recording flags derive from the state stream, not commands',
      () async {
        await init();

        states.add(const DuetRecording());
        await pumpEventQueue();
        expect(controller.value.isRecording, isTrue);
        expect(controller.value.isPaused, isFalse);
        expect(controller.value.isPreviewing, isTrue);

        states.add(const DuetPaused());
        await pumpEventQueue();
        expect(controller.value.isPaused, isTrue);
        expect(controller.value.isRecording, isTrue);

        // An auto-stop the app never commanded still lands.
        states.add(const DuetPreviewing());
        await pumpEventQueue();
        expect(controller.value.isRecording, isFalse);
        expect(controller.value.isPreviewing, isTrue);
      },
    );

    test('capture events populate error/info/photo/video fields', () async {
      await init();

      events
        ..add(const CaptureError(message: 'boom', code: 'x'))
        ..add(const CaptureInfo(message: 'thermal moderate'))
        ..add(const PhotoCaptured(filePath: '/p.jpg', cameraId: 'back0'))
        ..add(const VideoFileReady(filePath: '/v.mp4', cameraId: 'back0'));
      await pumpEventQueue();

      final value = controller.value;
      expect(value.lastError?.message, 'boom');
      expect(value.lastInfo?.message, 'thermal moderate');
      expect(value.lastPhotoPath, '/p.jpg');
      expect(value.lastVideoPath, '/v.mp4');

      controller.clearError();
      expect(controller.value.lastError, isNull);
      // Clearing the error leaves the rest untouched.
      expect(controller.value.lastVideoPath, '/v.mp4');
    });

    test('device rotation lands in the value', () async {
      await init();
      rotations.add(270);
      await pumpEventQueue();
      expect(controller.value.deviceRotationDegrees, 270);
    });
  });

  group('commands track control state', () {
    test('zoom, torch, exposure offset and locks', () async {
      when(
        () => platform.setZoom(
          any(),
          cameraId: any(named: 'cameraId'),
          ramp: any(named: 'ramp'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => platform.setTorch(any(), cameraId: any(named: 'cameraId')),
      ).thenAnswer((_) async {});
      when(
        () => platform.setExposureOffset(
          any(),
          cameraId: any(named: 'cameraId'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => platform.setFocusMode(any(), cameraId: any(named: 'cameraId')),
      ).thenAnswer((_) async {});
      when(
        () => platform.setExposureMode(
          any(),
          cameraId: any(named: 'cameraId'),
        ),
      ).thenAnswer((_) async {});

      await init();
      await controller.setZoom(2.5, ramp: const Duration(milliseconds: 300));
      await controller.setTorch(enabled: true);
      await controller.setExposureOffset(1.5);
      await controller.setFocusMode(DuetFocusMode.locked);
      await controller.setExposureMode(DuetExposureMode.locked);

      final value = controller.value;
      expect(value.zoom, 2.5);
      expect(value.torchEnabled, isTrue);
      expect(value.exposureOffset, 1.5);
      expect(value.focusLocked, isTrue);
      expect(value.exposureLocked, isTrue);

      await controller.setFocusMode(DuetFocusMode.auto);
      expect(controller.value.focusLocked, isFalse);
    });

    test('a failed command leaves the tracked value untouched', () async {
      when(
        () => platform.setTorch(any(), cameraId: any(named: 'cameraId')),
      ).thenThrow(Exception('no torch'));

      await init();
      await expectLater(
        controller.setTorch(enabled: true),
        throwsException,
      );
      expect(controller.value.torchEnabled, isFalse);
    });

    test('analysis and streaming flags follow their commands', () async {
      when(() => platform.startFrameAnalysis(any())).thenAnswer((_) async {});
      when(platform.stopFrameAnalysis).thenAnswer((_) async {});
      when(() => platform.startStreaming(any())).thenAnswer((_) async {});
      when(platform.stopStreaming).thenAnswer((_) async {});

      await init();
      await controller.startFrameAnalysis();
      await controller.startStreaming();
      expect(controller.value.isAnalyzing, isTrue);
      expect(controller.value.isStreaming, isTrue);

      await controller.stopFrameAnalysis();
      await controller.stopStreaming();
      expect(controller.value.isAnalyzing, isFalse);
      expect(controller.value.isStreaming, isFalse);
    });

    test('switchCamera retargets and drops lens-specific flags', () async {
      when(() => platform.switchCamera(any())).thenAnswer((_) async {});
      when(() => platform.startFrameAnalysis(any())).thenAnswer((_) async {});

      await init();
      await controller.startFrameAnalysis();
      await controller.switchCamera('front1');

      final value = controller.value;
      expect(value.activeCameraId, 'front1');
      expect(value.activeCamera?.lensDirection, DuetLensDirection.front);
      expect(value.isAnalyzing, isFalse);
    });

    test('takePicture records the path', () async {
      when(
        () => platform.takePicture(
          cameraId: any(named: 'cameraId'),
          jpegQuality: any(named: 'jpegQuality'),
          flash: any(named: 'flash'),
        ),
      ).thenAnswer((_) async => '/shot.jpg');

      await init();
      final path = await controller.takePicture(flash: DuetFlashMode.auto);
      expect(path, '/shot.jpg');
      expect(controller.value.lastPhotoPath, '/shot.jpg');
    });
  });

  group('dispose', () {
    test('tears down the session and stops mirroring', () async {
      await init();
      await controller.dispose();

      verify(platform.dispose).called(1);
      // Late events after dispose must not throw against a disposed
      // notifier.
      states.add(const DuetRecording());
      events.add(const CaptureError(message: 'late'));
      await pumpEventQueue();
    });
  });
}
