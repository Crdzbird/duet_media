import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockDuetMediaPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements DuetMediaPlatform {}

void main() {
  late MockDuetMediaPlatform mockPlatform;
  late DuetMedia media;

  setUpAll(() {
    registerFallbackValue(const DuetFrameAnalysisConfig());
    registerFallbackValue(const DuetStreamConfig());
  });

  setUp(() {
    mockPlatform = MockDuetMediaPlatform();
    media = DuetMedia(platform: mockPlatform);
  });

  group('DuetMedia', () {
    test('state delegates to platform', () {
      when(() => mockPlatform.state).thenReturn(const DuetUninitialized());
      expect(media.state, isA<DuetUninitialized>());
    });

    test('queryDeviceCapabilities delegates to platform', () async {
      const caps = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.fhd1080,
        cameras: [],
      );
      when(
        () => mockPlatform.queryDeviceCapabilities(),
      ).thenAnswer((_) async => caps);

      final result = await media.queryDeviceCapabilities();

      expect(result.supportsDualCamera, isFalse);
      expect(result.cameras, isEmpty);
    });

    test('startPreview delegates to platform', () async {
      when(() => mockPlatform.startPreview()).thenAnswer((_) async {});

      await media.startPreview();

      verify(() => mockPlatform.startPreview()).called(1);
    });

    test('getPerfStats delegates to platform', () async {
      const stats = [
        DuetCameraPerfStats(
          cameraId: '0',
          analyzedFrames: 5,
          droppedFrames: 1,
          analyzedFps: 8,
          stagingCopyUs: 100,
          nativeAnalysisUs: 30000,
        ),
      ];
      when(() => mockPlatform.getPerfStats()).thenAnswer((_) async => stats);

      expect(await media.getPerfStats(), stats);
    });

    test('switchCamera delegates to platform', () async {
      when(() => mockPlatform.switchCamera(any())).thenAnswer((_) async {});

      await media.switchCamera('front_camera');

      verify(() => mockPlatform.switchCamera('front_camera')).called(1);
    });

    test('stopRecording delegates to platform', () async {
      when(() => mockPlatform.stopRecording()).thenAnswer((_) async {});

      await media.stopRecording();

      verify(() => mockPlatform.stopRecording()).called(1);
    });

    test('takePicture delegates to platform', () async {
      when(
        () => mockPlatform.takePicture(cameraId: any(named: 'cameraId')),
      ).thenAnswer((_) async => '/path/to/photo.jpg');

      final path = await media.takePicture();

      expect(path, '/path/to/photo.jpg');
    });

    test('dispose delegates to platform', () async {
      when(() => mockPlatform.dispose()).thenAnswer((_) async {});

      await media.dispose();

      verify(() => mockPlatform.dispose()).called(1);
    });

    test('stateStream delegates to platform', () {
      when(
        () => mockPlatform.stateStream,
      ).thenAnswer((_) => const Stream.empty());

      expect(media.stateStream, emitsDone);
      verify(() => mockPlatform.stateStream).called(1);
    });

    test('startRecording forwards audioEnabled', () async {
      when(() => mockPlatform.state).thenReturn(const DuetPreviewing());
      when(
        () => mockPlatform.captureEventStream,
      ).thenAnswer((_) => const Stream.empty());
      when(
        () => mockPlatform.startRecording(
          outputDirectory: any(named: 'outputDirectory'),
          videoBitrate: any(named: 'videoBitrate'),
          maxDuration: any(named: 'maxDuration'),
          audioEnabled: any(named: 'audioEnabled'),
        ),
      ).thenAnswer((_) async {});

      await media.startRecording(audioEnabled: false);

      verify(() => mockPlatform.startRecording(audioEnabled: false)).called(1);
    });

    test('startFrameAnalysis forwards the config', () async {
      when(
        () => mockPlatform.startFrameAnalysis(any()),
      ).thenAnswer((_) async {});

      const config = DuetFrameAnalysisConfig(modelPath: '/m.tflite');
      await media.startFrameAnalysis(config);

      verify(() => mockPlatform.startFrameAnalysis(config)).called(1);
    });

    test('startFrameAnalysis defaults to the default config', () async {
      when(
        () => mockPlatform.startFrameAnalysis(any()),
      ).thenAnswer((_) async {});

      await media.startFrameAnalysis();

      verify(
        () => mockPlatform.startFrameAnalysis(
          // Asserting the exact default reaching the platform is the test.
          // ignore: avoid_redundant_argument_values
          const DuetFrameAnalysisConfig(),
        ),
      ).called(1);
    });

    test('startStreaming defaults to a never-ending stream config', () async {
      when(() => mockPlatform.startStreaming(any())).thenAnswer((_) async {});

      await media.startStreaming();

      verify(
        () => mockPlatform.startStreaming(const DuetStreamConfig()),
      ).called(1);
      expect(const DuetStreamConfig().duration, isNull);
    });

    test('startStreaming passes live frame settings through', () async {
      when(() => mockPlatform.startStreaming(any())).thenAnswer((_) async {});
      const config = DuetStreamConfig(
        live: DuetLiveFrameSettings(
          size: DuetLiveFrameSize.bounds(width: 1280, height: 720),
          aspectRatio: DuetLiveAspectRatio.sixteenByNine,
        ),
      );

      await media.startStreaming(config);

      verify(() => mockPlatform.startStreaming(config)).called(1);
    });

    test('setTorch delegates to platform', () async {
      when(
        () => mockPlatform.setTorch(any(), cameraId: any(named: 'cameraId')),
      ).thenAnswer((_) async {});

      await media.setTorch(true, cameraId: 'cam0');

      verify(() => mockPlatform.setTorch(true, cameraId: 'cam0')).called(1);
    });

    test('setZoom delegates to platform', () async {
      when(
        () => mockPlatform.setZoom(any(), cameraId: any(named: 'cameraId')),
      ).thenAnswer((_) async {});

      await media.setZoom(3);

      verify(() => mockPlatform.setZoom(3)).called(1);
    });

    test('setFocusPoint delegates the offset', () async {
      when(
        () =>
            mockPlatform.setFocusPoint(any(), cameraId: any(named: 'cameraId')),
      ).thenAnswer((_) async {});

      await media.setFocusPoint(const Offset(0.4, 0.6));

      verify(
        () => mockPlatform.setFocusPoint(const Offset(0.4, 0.6)),
      ).called(1);
    });

    test('setExposurePoint delegates a null reset', () async {
      when(
        () => mockPlatform.setExposurePoint(
          any(),
          cameraId: any(named: 'cameraId'),
        ),
      ).thenAnswer((_) async {});

      await media.setExposurePoint(null, cameraId: 'cam1');

      verify(
        () => mockPlatform.setExposurePoint(null, cameraId: 'cam1'),
      ).called(1);
    });
  });
}
