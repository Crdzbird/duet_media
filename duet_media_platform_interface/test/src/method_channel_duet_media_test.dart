import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records every host call and its arguments; optionally throws a
/// [PlatformException] so command-failure paths can be exercised without
/// a real platform channel.
class _RecordingHostApi extends DuetMediaHostApi {
  final calls = <String>[];
  PlatformException? error;

  ApiFrameAnalysisConfig? frameAnalysisConfig;
  bool? previewEnabledArg;

  @override
  Future<ApiTextureIds> initialize(
    ApiCameraMode mode,
    ApiResolutionConfig? primaryResolution,
    ApiResolutionConfig? secondaryResolution,
    bool? previewEnabled,
  ) async {
    previewEnabledArg = previewEnabled;
    _record('initialize');
    return ApiTextureIds(primary: 1);
  }

  ApiStreamConfig? streamConfig;
  List<Object?>? recordingArgs;
  List<Object?>? torchArgs;
  List<Object?>? zoomArgs;
  List<Object?>? focusArgs;
  List<Object?>? exposureArgs;

  void _record(String name) {
    calls.add(name);
    final e = error;
    if (e != null) throw e;
  }

  @override
  Future<void> startPreview() async => _record('startPreview');

  @override
  Future<void> stopPreview() async => _record('stopPreview');

  String? switchedCameraId;

  @override
  Future<void> switchCamera(String cameraId) async {
    switchedCameraId = cameraId;
    _record('switchCamera');
  }

  List<ApiCameraPerfStats> perfStats = [];

  @override
  Future<List<ApiCameraPerfStats>> getPerfStats() async {
    _record('getPerfStats');
    return perfStats;
  }

  @override
  Future<void> startRecording(
    String? outputDirectory,
    int? videoBitrate,
    int? maxDurationMs,
    bool? audioEnabled,
    String? videoCodec,
    String? engine,
    double? timelapseSpeed,
    ApiCompositeConfig? composite,
    ApiBackgroundRecordingConfig? background,
  ) async {
    recordingArgs = [
      outputDirectory,
      videoBitrate,
      maxDurationMs,
      audioEnabled,
      videoCodec,
      engine,
      timelapseSpeed,
    ];
    compositeArg = composite;
    backgroundArg = background;
    _record('startRecording');
  }

  ApiCompositeConfig? compositeArg;
  ApiBackgroundRecordingConfig? backgroundArg;
  final List<bool> suspendCalls = [];

  @override
  Future<void> setAnalysisSuspended(bool suspended) async {
    suspendCalls.add(suspended);
  }

  @override
  Future<void> pauseRecording() async => _record('pauseRecording');

  @override
  Future<void> resumeRecording() async => _record('resumeRecording');

  @override
  Future<void> stopRecording() async => _record('stopRecording');

  @override
  Future<void> disposeCamera() async => _record('disposeCamera');

  @override
  Future<void> startFrameAnalysis(ApiFrameAnalysisConfig config) async {
    frameAnalysisConfig = config;
    _record('startFrameAnalysis');
  }

  @override
  Future<void> stopFrameAnalysis() async => _record('stopFrameAnalysis');

  String? swappedModelPath;

  List<Object?>? galleryArgs;

  @override
  Future<String> saveToGallery(
    String filePath,
    String? album,
    double? latitude,
    double? longitude,
  ) async {
    galleryArgs = [filePath, album, latitude, longitude];
    _record('saveToGallery');
    return 'content://media/42';
  }

  @override
  Future<void> setDetectionModel(String modelPath) async {
    swappedModelPath = modelPath;
    _record('setDetectionModel');
  }

  @override
  Future<void> startStreaming(ApiStreamConfig config) async {
    streamConfig = config;
    _record('startStreaming');
  }

  @override
  Future<void> stopStreaming() async => _record('stopStreaming');

  @override
  Future<void> setTorch(bool enabled, String? cameraId) async {
    torchArgs = [enabled, cameraId];
    _record('setTorch');
  }

  @override
  Future<void> setZoom(
    double zoom,
    String? cameraId,
    int? rampDurationMs,
  ) async {
    zoomArgs = [zoom, cameraId, rampDurationMs];
    _record('setZoom');
  }

  @override
  Future<void> setFocusPoint(double? x, double? y, String? cameraId) async {
    focusArgs = [x, y, cameraId];
    _record('setFocusPoint');
  }

  @override
  Future<void> setExposurePoint(
    double? x,
    double? y,
    String? cameraId,
  ) async {
    exposureArgs = [x, y, cameraId];
    _record('setExposurePoint');
  }

  /// What the host reports for object detection. `null` is the wire state
  /// of a host that predates the field.
  bool? supportsObjectDetection;

  /// Concurrency as the host reports it. `null` is a host predating the
  /// field (roadmap N4).
  int? maxConcurrentCameras;
  List<ApiConcurrentCameraSet>? concurrentCameraSets;
  bool capsSupportsDual = false;
  List<ApiCameraDescription> capsCameras = [];

  @override
  Future<ApiDeviceCapabilities> queryDeviceCapabilities() async {
    _record('queryDeviceCapabilities');
    return ApiDeviceCapabilities(
      supportsDualCamera: capsSupportsDual,
      maxSingleResolution: ApiResolutionPreset.hd720,
      cameras: capsCameras,
      supportsObjectDetection: supportsObjectDetection,
      maxConcurrentCameras: maxConcurrentCameras,
      concurrentCameraSets: concurrentCameraSets,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RecordingHostApi hostApi;
  late MethodChannelDuetMedia platform;

  setUp(() {
    hostApi = _RecordingHostApi();
    platform = MethodChannelDuetMedia(hostApi: hostApi);
  });

  const flutterApiPrefix =
      'dev.flutter.pigeon.duet_media_platform_interface.DuetMediaFlutterApi';

  /// Dispatches a native → Dart Pigeon message exactly as the engine
  /// would, exercising the full decode path.
  Future<void> sendFlutterApiMessage(String method, Object event) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          '$flutterApiPrefix.$method',
          DuetMediaFlutterApi.pigeonChannelCodec.encodeMessage(<Object?>[
            event,
          ]),
          (_) {},
        );
  }

  Future<void> sendCaptureEvent(ApiCaptureEvent event) =>
      sendFlutterApiMessage('onCaptureEvent', event);

  group('MethodChannelDuetMedia', () {
    test('is the default DuetMediaPlatform instance', () {
      expect(DuetMediaPlatform.instance, isA<MethodChannelDuetMedia>());
    });

    test('initial state is uninitialized', () {
      expect(platform.state, isA<DuetUninitialized>());
    });

    test('captureEventStream is a broadcast stream', () {
      expect(platform.captureEventStream.isBroadcast, isTrue);
    });
  });

  group('startFrameAnalysis mapping', () {
    test('maps every DuetFrameAnalysisConfig field to the api type', () async {
      await platform.startFrameAnalysis(
        const DuetFrameAnalysisConfig(
          skipFrames: 5,
          enableHumanDetection: true,
          motionThreshold: 0.2,
          motionDeadZone: 30,
          modelPath: '/models/det.tflite',
          detectionThreshold: 0.75,
          actions: DuetDetectionActions(
            takePhoto: true,
            startRecording: true,
            startStreaming: true,
            photoOutputDirectory: '/photos',
            videoOutputDirectory: '/videos',
            recordingDuration: Duration(seconds: 8),
            photoJpegQuality: 85,
            photoInterval: Duration(seconds: 4),
            maxRecordingDuration: Duration(minutes: 1),
            videoBitrate: 2000000,
          ),
          debounce: Duration(seconds: 2),
          stream: DuetStreamConfig(
            fps: 10,
            jpegQuality: 90,
            maxWidth: 1280,
            duration: Duration(seconds: 6),
            camera: DuetDetectionCamera.front,
          ),
          camera: DuetDetectionCamera.both,
          allowedObjects: {DuetDetectedObject.person, DuetDetectedObject.dog},
          consecutiveHits: 3,
          lowLightThreshold: 0.25,
          preferredDelegate: 'xnnpack',
          analysisLoadTarget: 0.5,
          maxDetections: 32,
          perClassActions: {
            DuetDetectedObject.person: DuetDetectionActions(
              startRecording: true,
            ),
            DuetDetectedObject.dog: DuetDetectionActions(
              takePhoto: true,
              photoJpegQuality: 70,
            ),
          },
        ),
      );

      final api = hostApi.frameAnalysisConfig!;
      expect(api.skipFrames, 5);
      expect(api.enableHumanDetection, isTrue);
      expect(api.motionThreshold, 0.2);
      expect(api.motionDeadZone, 30);
      expect(api.modelPath, '/models/det.tflite');
      expect(api.detectionThreshold, 0.75);
      expect(api.debounceMs, 2000);
      expect(api.camera, ApiDetectionCamera.both);
      expect(api.allowedClassIds, unorderedEquals(<int>[0, 17]));
      expect(api.consecutiveHits, 3);
      expect(api.lowLightThreshold, 0.25);
      expect(api.preferredDelegate, 'xnnpack');
      expect(api.analysisLoadTarget, 0.5);
      expect(api.maxDetections, 32);

      // Per-class overrides (F2.4): person (0) records, dog (17) photos.
      final overrides = {
        for (final o in api.classActions!) o.classId: o.actions,
      };
      expect(overrides.keys, unorderedEquals(<int>[0, 17]));
      expect(overrides[0]!.startRecording, isTrue);
      expect(overrides[0]!.takePhoto, isFalse);
      expect(overrides[17]!.takePhoto, isTrue);
      expect(overrides[17]!.photoJpegQuality, 70);

      final actions = api.actions!;
      expect(actions.takePhoto, isTrue);
      expect(actions.startRecording, isTrue);
      expect(actions.startStreaming, isTrue);
      expect(actions.photoOutputDirectory, '/photos');
      expect(actions.videoOutputDirectory, '/videos');
      expect(actions.recordingDurationMs, 8000);
      expect(actions.photoJpegQuality, 85);
      expect(actions.photoIntervalMs, 4000);
      expect(actions.maxRecordingDurationMs, 60000);
      expect(actions.videoBitrate, 2000000);

      final stream = api.stream!;
      expect(stream.fps, 10);
      expect(stream.jpegQuality, 90);
      expect(stream.maxWidth, 1280);
      expect(stream.durationMs, 6000);
      expect(stream.camera, ApiDetectionCamera.front);
    });

    test('no-argument call sends the documented defaults', () async {
      await platform.startFrameAnalysis();

      final api = hostApi.frameAnalysisConfig!;
      expect(api.skipFrames, 3);
      expect(api.enableHumanDetection, isFalse);
      expect(api.motionThreshold, 0.05);
      expect(api.motionDeadZone, 15);
      expect(api.modelPath, isNull);
      expect(api.detectionThreshold, 0.5);
      expect(api.debounceMs, 3000);
      expect(api.camera, ApiDetectionCamera.back);
      expect(api.allowedClassIds, isEmpty);
      expect(api.consecutiveHits, 1);
      expect(api.lowLightThreshold, 0.15);
      expect(api.preferredDelegate, isNull);
      expect(api.analysisLoadTarget, isNull);
      expect(api.maxDetections, 16);
      expect(api.classActions, isEmpty);
      // Default actions trigger nothing.
      expect(api.actions!.takePhoto, isFalse);
      expect(api.actions!.startRecording, isFalse);
      expect(api.actions!.startStreaming, isFalse);
      // Null stream duration: native applies its 10s detection window.
      expect(api.stream!.durationMs, isNull);
    });

    test('motion gating is off by default, with a 5 s keep-alive', () async {
      await platform.startFrameAnalysis();
      expect(hostApi.frameAnalysisConfig!.modelOnMotionOnly, isFalse);
      expect(hostApi.frameAnalysisConfig!.modelKeepAliveMs, 5000);
    });

    test('motion gating and keep-alive reach the platform', () async {
      await platform.startFrameAnalysis(
        const DuetFrameAnalysisConfig(
          modelOnMotionOnly: true,
          modelKeepAlive: Duration(seconds: 2),
          analysisThreads: 2,
        ),
      );
      expect(hostApi.frameAnalysisConfig!.modelOnMotionOnly, isTrue);
      expect(hostApi.frameAnalysisConfig!.modelKeepAliveMs, 2000);
      expect(hostApi.frameAnalysisConfig!.analysisThreads, 2);
    });

    test('the eco profile gates on motion and caps load and threads', () async {
      await platform.startFrameAnalysis(
        DuetFrameAnalysisConfig.forProfile(DuetPowerProfile.eco),
      );
      final api = hostApi.frameAnalysisConfig!;
      expect(api.powerProfile, 'eco');
      expect(api.modelOnMotionOnly, isTrue);
      expect(api.analysisLoadTarget, 0.2);
      expect(api.analysisThreads, 2);
    });

    test('the performance profile caps nothing', () async {
      await platform.startFrameAnalysis(
        DuetFrameAnalysisConfig.forProfile(DuetPowerProfile.performance),
      );
      final api = hostApi.frameAnalysisConfig!;
      expect(api.powerProfile, 'performance');
      expect(api.modelOnMotionOnly, isFalse);
      expect(api.analysisLoadTarget, isNull);
      expect(api.skipFrames, 1);
    });

    test('an explicit value overrides what the profile would pick', () async {
      await platform.startFrameAnalysis(
        DuetFrameAnalysisConfig.forProfile(
          DuetPowerProfile.eco,
          modelOnMotionOnly: false,
          analysisThreads: 4,
        ),
      );
      final api = hostApi.frameAnalysisConfig!;
      expect(api.modelOnMotionOnly, isFalse);
      expect(api.analysisThreads, 4);
      // Un-overridden knobs still come from the profile.
      expect(api.analysisLoadTarget, 0.2);
    });

    test('forProfile carries an explicit motion threshold', () async {
      await platform.startFrameAnalysis(
        DuetFrameAnalysisConfig.forProfile(
          DuetPowerProfile.eco,
          motionThreshold: 0.12,
        ),
      );
      final api = hostApi.frameAnalysisConfig!;
      expect(api.motionThreshold, 0.12);
      expect(api.powerProfile, 'eco');
      expect(api.modelOnMotionOnly, isTrue);
    });

    test('forProfile keeps the 0.05 motion threshold by default', () async {
      for (final profile in DuetPowerProfile.values) {
        await platform.startFrameAnalysis(
          DuetFrameAnalysisConfig.forProfile(profile),
        );
        expect(hostApi.frameAnalysisConfig!.motionThreshold, 0.05);
      }
    });

    test('forProfile accepts both ends of the motion threshold range', () {
      expect(
        DuetFrameAnalysisConfig.forProfile(
          DuetPowerProfile.balanced,
          motionThreshold: 0,
        ).motionThreshold,
        0,
      );
      expect(
        DuetFrameAnalysisConfig.forProfile(
          DuetPowerProfile.balanced,
          motionThreshold: 1,
        ).motionThreshold,
        1,
      );
    });

    test('a motion threshold outside 0.0-1.0 fails the assertion', () {
      for (final bad in [-0.01, 1.01, double.nan, double.infinity]) {
        expect(
          () => DuetFrameAnalysisConfig.forProfile(
            DuetPowerProfile.eco,
            motionThreshold: bad,
          ),
          throwsA(isA<AssertionError>()),
          reason: 'forProfile($bad)',
        );
        expect(
          () => DuetFrameAnalysisConfig(motionThreshold: bad),
          throwsA(isA<AssertionError>()),
          reason: 'DuetFrameAnalysisConfig($bad)',
        );
      }
    });

    test('the motion threshold takes part in equality', () {
      expect(
        DuetFrameAnalysisConfig.forProfile(
          DuetPowerProfile.eco,
          motionThreshold: 0.2,
        ),
        isNot(DuetFrameAnalysisConfig.forProfile(DuetPowerProfile.eco)),
      );
    });

    test('previewEnabled defaults true and is forwarded when false', () async {
      await platform.initialize(
        mode: const SingleCameraMode(cameraId: '0'),
      );
      expect(hostApi.previewEnabledArg, isTrue);
      await platform.initialize(
        mode: const SingleCameraMode(cameraId: '0'),
        previewEnabled: false,
      );
      expect(hostApi.previewEnabledArg, isFalse);
    });

    test('duty cycle reaches the platform in milliseconds', () async {
      await platform.startFrameAnalysis(
        const DuetFrameAnalysisConfig(
          analysisDutyCycle: DuetAnalysisDutyCycle(
            on: Duration(seconds: 2),
            off: Duration(seconds: 8),
          ),
        ),
      );
      expect(hostApi.frameAnalysisConfig!.analysisDutyOnMs, 2000);
      expect(hostApi.frameAnalysisConfig!.analysisDutyOffMs, 8000);
    });

    test('duty ratio describes the fraction of time spent analysing', () {
      const cycle = DuetAnalysisDutyCycle(
        on: Duration(seconds: 2),
        off: Duration(seconds: 8),
      );
      expect(cycle.ratio, 0.2);
      const continuous = DuetAnalysisDutyCycle(
        on: Duration(seconds: 1),
        off: Duration.zero,
      );
      expect(continuous.ratio, 1.0);
    });

    test('suspendWhenIdle suspends with no listener and no actions', () async {
      hostApi.suspendCalls.clear();
      await platform.startFrameAnalysis(
        const DuetFrameAnalysisConfig(suspendWhenIdle: true),
      );
      expect(hostApi.suspendCalls, [true]);

      final sub = platform.analysisStream.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      expect(hostApi.suspendCalls, [true, false]);

      await sub.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(hostApi.suspendCalls, [true, false, true]);
    });

    test('auto-actions keep analysis running with no listener', () async {
      hostApi.suspendCalls.clear();
      await platform.startFrameAnalysis(
        const DuetFrameAnalysisConfig(
          suspendWhenIdle: true,
          actions: DuetDetectionActions(takePhoto: true),
        ),
      );
      expect(hostApi.suspendCalls, isEmpty);
    });

    test('an unknown-only allowlist maps to [-1], not "accept all"', () async {
      await platform.startFrameAnalysis(
        const DuetFrameAnalysisConfig(
          allowedObjects: {DuetDetectedObject.unknown},
        ),
      );

      expect(hostApi.frameAnalysisConfig!.allowedClassIds, [-1]);
    });

    test('unknown mixed into an allowlist keeps the real class ids', () async {
      await platform.startFrameAnalysis(
        const DuetFrameAnalysisConfig(
          allowedObjects: {
            DuetDetectedObject.unknown,
            DuetDetectedObject.person,
          },
        ),
      );

      expect(
        hostApi.frameAnalysisConfig!.allowedClassIds,
        unorderedEquals(<int>[-1, 0]),
      );
    });
  });

  group('saveToGallery', () {
    test('passes args through and returns the gallery id', () async {
      final id = await platform.saveToGallery(
        '/v.mp4',
        album: 'Trips',
        latitude: 43.36,
        longitude: -8.41,
      );
      expect(id, 'content://media/42');
      expect(hostApi.galleryArgs, ['/v.mp4', 'Trips', 43.36, -8.41]);
    });
  });

  group('setDetectionModel', () {
    test('passes the model path through to the host api', () async {
      await platform.setDetectionModel('/models/swapped.tflite');
      expect(hostApi.swappedModelPath, '/models/swapped.tflite');
      expect(hostApi.calls, contains('setDetectionModel'));
    });
  });

  group('startStreaming mapping', () {
    test('default config streams until stopped (null duration)', () async {
      await platform.startStreaming();

      final api = hostApi.streamConfig!;
      expect(api.durationMs, isNull);
      expect(api.fps, 5);
      expect(api.jpegQuality, 70);
      expect(api.maxWidth, 640);
      expect(api.camera, ApiDetectionCamera.back);
    });

    test('maps camera enum and explicit duration', () async {
      await platform.startStreaming(
        const DuetStreamConfig(
          duration: Duration(seconds: 7),
          camera: DuetDetectionCamera.both,
        ),
      );

      final api = hostApi.streamConfig!;
      expect(api.durationMs, 7000);
      expect(api.camera, ApiDetectionCamera.both);
    });

    test('leaves live null when nothing is set (original stream)', () async {
      await platform.startStreaming();
      expect(hostApi.streamConfig!.live, isNull);
    });

    test('maps a width and height box with a fixed ratio', () async {
      await platform.startStreaming(
        const DuetStreamConfig(
          live: DuetLiveFrameSettings(
            size: DuetLiveFrameSize.bounds(width: 1280, height: 720),
            aspectRatio: DuetLiveAspectRatio.sixteenByNine,
            jpegQuality: 85,
          ),
        ),
      );

      final live = hostApi.streamConfig!.live!;
      expect(live.longEdge, isNull);
      expect(live.maxWidth, 1280);
      expect(live.maxHeight, 720);
      expect(live.aspectRatio, closeTo(16 / 9, 1e-9));
      expect(live.jpegQuality, 85);
    });

    test('maps a long edge with the sensor ratio and a free ratio', () async {
      await platform.startStreaming(
        const DuetStreamConfig(
          live: DuetLiveFrameSettings(size: DuetLiveFrameSize.longEdge(640)),
        ),
      );
      final sensor = hostApi.streamConfig!.live!;
      expect(sensor.longEdge, 640);
      expect(sensor.maxWidth, isNull);
      expect(sensor.aspectRatio, isNull);
      expect(sensor.jpegQuality, 70);

      await platform.startStreaming(
        const DuetStreamConfig(
          live: DuetLiveFrameSettings(
            size: DuetLiveFrameSize.longEdge(720),
            aspectRatio: DuetLiveAspectRatio.free(1.5),
          ),
        ),
      );
      expect(hostApi.streamConfig!.live!.aspectRatio, 1.5);
    });
  });

  group('stream frames', () {
    test('carry the delivered and source sizes and the drop count', () async {
      final frames = <DuetStreamFrame>[];
      final sub = platform.streamFrameStream.listen(frames.add);
      addTearDown(sub.cancel);

      await sendFlutterApiMessage(
        'onStreamFrame',
        ApiStreamFrame(
          jpegBytes: Uint8List.fromList([1, 2, 3]),
          width: 1280,
          height: 720,
          rotationDegrees: 90,
          cameraId: 'cam0',
          sourceWidth: 1280,
          sourceHeight: 960,
          droppedFrames: 4,
        ),
      );
      await sendFlutterApiMessage(
        'onStreamFrame',
        ApiStreamFrame(jpegBytes: Uint8List(0), width: 320, height: 240),
      );
      await pumpEventQueue();

      expect(frames, hasLength(2));
      expect(frames.first.width, 1280);
      expect(frames.first.height, 720);
      expect(frames.first.sourceWidth, 1280);
      expect(frames.first.sourceHeight, 960);
      expect(frames.first.droppedFrames, 4);
      expect(frames.last.sourceWidth, isNull);
      expect(frames.last.droppedFrames, 0);
    });
  });

  group('camera controls', () {
    test('setTorch passes enabled and cameraId through', () async {
      await platform.setTorch(true, cameraId: 'cam0');
      expect(hostApi.torchArgs, [true, 'cam0']);

      await platform.setTorch(false);
      expect(hostApi.torchArgs, [false, null]);
    });

    test('setZoom passes zoom and cameraId through', () async {
      await platform.setZoom(2.5, cameraId: 'cam1');
      expect(hostApi.zoomArgs, [2.5, 'cam1', null]);
    });

    test('setZoom converts the ramp duration to milliseconds', () async {
      await platform.setZoom(
        3,
        cameraId: 'cam1',
        ramp: const Duration(milliseconds: 750),
      );
      expect(hostApi.zoomArgs, [3.0, 'cam1', 750]);
    });

    test('setFocusPoint maps Offset to x/y', () async {
      await platform.setFocusPoint(const Offset(0.25, 0.75), cameraId: 'cam0');
      expect(hostApi.focusArgs, [0.25, 0.75, 'cam0']);
    });

    test('setFocusPoint null resets with null coordinates', () async {
      await platform.setFocusPoint(null);
      expect(hostApi.focusArgs, [null, null, null]);
    });

    test('setExposurePoint maps Offset to x/y and null resets', () async {
      await platform.setExposurePoint(const Offset(0.5, 0.1));
      expect(hostApi.exposureArgs, [0.5, 0.1, null]);

      await platform.setExposurePoint(null, cameraId: 'cam1');
      expect(hostApi.exposureArgs, [null, null, 'cam1']);
    });
  });

  group('startRecording', () {
    test('passes audioEnabled true, h264, mediaRecorder by default', () async {
      await platform.startRecording();
      expect(
        hostApi.recordingArgs,
        [null, null, null, true, 'h264', 'mediaRecorder', null],
      );
    });

    test('passes all arguments through', () async {
      await platform.startRecording(
        outputDirectory: '/videos',
        videoBitrate: 1000000,
        maxDuration: const Duration(seconds: 30),
        audioEnabled: false,
        codec: DuetVideoCodec.hevc,
        engine: DuetRecordingEngine.mediaCodec,
        timelapseSpeed: 8,
        composite: const DuetCompositeConfig(
          layout: DuetCompositeLayout.sideBySide,
          pipPosition: DuetPipPosition.topLeft,
          pipFraction: 0.25,
          frontIsMain: true,
        ),
      );
      expect(
        hostApi.recordingArgs,
        ['/videos', 1000000, 30000, false, 'hevc', 'mediaCodec', 8.0],
      );
      final composite = hostApi.compositeArg!;
      expect(composite.layout, 'sideBySide');
      expect(composite.pipPosition, 'topLeft');
      expect(composite.pipFraction, 0.25);
      expect(composite.frontIsMain, isTrue);
    });

    test('startPreview does not downgrade a live recording', () async {
      await platform.startRecording();
      expect(platform.state, isA<DuetRecording>());
      // What an app does on resume when a background recording survived.
      await platform.startPreview();
      expect(
        platform.state,
        isA<DuetRecording>(),
        reason: 'a running recording must not be reported as previewing',
      );
    });

    test('background keep-alive is opt-in', () async {
      await platform.startRecording();
      expect(hostApi.backgroundArg, isNull);
    });

    test('passes the background notification config through', () async {
      await platform.startRecording(
        background: const DuetBackgroundRecording(
          notificationTitle: 'Recording',
          notificationText: 'Tap to return',
          notificationIcon: 'ic_rec',
        ),
      );
      final background = hostApi.backgroundArg!;
      expect(background.notificationTitle, 'Recording');
      expect(background.notificationText, 'Tap to return');
      expect(background.notificationIcon, 'ic_rec');
    });
  });

  group('perf stats', () {
    test('maps native stats and computes the dropped ratio', () async {
      hostApi.perfStats = [
        ApiCameraPerfStats(
          cameraId: '0',
          analyzedFrames: 90,
          droppedFrames: 10,
          analyzedFps: 9.7,
          stagingCopyUs: 850.5,
          nativeAnalysisUs: 41250,
          activeDelegate: 'xnnpack',
          effectiveSkipFrames: 7,
        ),
      ];

      final stats = await platform.getPerfStats();

      expect(stats, hasLength(1));
      final s = stats.single;
      expect(s.cameraId, '0');
      expect(s.analyzedFrames, 90);
      expect(s.droppedFrames, 10);
      expect(s.analyzedFps, 9.7);
      expect(s.stagingCopyUs, 850.5);
      expect(s.nativeAnalysisUs, 41250.0);
      expect(s.activeDelegate, 'xnnpack');
      expect(s.effectiveSkipFrames, 7);
      expect(s.droppedRatio, closeTo(0.1, 1e-9));
    });

    test('empty while no analysis runs', () async {
      expect(await platform.getPerfStats(), isEmpty);
    });
  });

  group('analysis result mapping', () {
    test('maps detection bounding boxes', () async {
      final results = <DuetAnalysisResult>[];
      final sub = platform.analysisStream.listen(results.add);
      addTearDown(sub.cancel);

      await sendFlutterApiMessage(
        'onAnalysisResult',
        ApiAnalysisResult(
          motionDetected: true,
          changePercentage: 0.4,
          humanDetected: false,
          humanConfidence: 0,
          objectDetected: true,
          objectClassId: 0,
          objectScore: 0.9,
          detections: [
            ApiDetectionBox(
              classId: 0,
              score: 0.9,
              ymin: 0.1,
              xmin: 0.2,
              ymax: 0.7,
              xmax: 0.6,
            ),
            ApiDetectionBox(
              classId: 17,
              score: 0.6,
              ymin: 0.5,
              xmin: 0.5,
              ymax: 0.9,
              xmax: 0.9,
            ),
          ],
        ),
      );
      await pumpEventQueue();

      final boxes = results.single.detections;
      expect(boxes, hasLength(2));
      expect(boxes![0].object, DuetDetectedObject.person);
      expect(boxes[0].score, 0.9);
      expect(boxes[0].toRect, const Rect.fromLTRB(0.2, 0.1, 0.6, 0.7));
      expect(boxes[1].object, DuetDetectedObject.dog);
    });

    test('maps lens, luminance, low-light, and object type', () async {
      final results = <DuetAnalysisResult>[];
      final sub = platform.analysisStream.listen(results.add);
      addTearDown(sub.cancel);

      await sendFlutterApiMessage(
        'onAnalysisResult',
        ApiAnalysisResult(
          motionDetected: true,
          changePercentage: 0.4,
          humanDetected: true,
          humanConfidence: 0.9,
          objectDetected: true,
          objectClassId: 0,
          objectScore: 0.8,
          lensDirection: ApiLensDirection.front,
          cameraId: 'cam1',
          luminance: 0.12,
          lowLight: true,
        ),
      );
      await sendFlutterApiMessage(
        'onAnalysisResult',
        ApiAnalysisResult(
          motionDetected: false,
          changePercentage: 0,
          humanDetected: false,
          humanConfidence: 0,
          objectDetected: false,
          objectScore: 0,
        ),
      );
      await pumpEventQueue();

      expect(results, hasLength(2));
      final detected = results.first;
      expect(detected.motionDetected, isTrue);
      expect(detected.changePercentage, 0.4);
      expect(detected.humanDetected, isTrue);
      expect(detected.humanConfidence, 0.9);
      expect(detected.objectDetected, isTrue);
      expect(detected.objectType, DuetDetectedObject.person);
      expect(detected.objectScore, 0.8);
      expect(detected.lensDirection, DuetLensDirection.front);
      expect(detected.cameraId, 'cam1');
      expect(detected.luminance, 0.12);
      expect(detected.isLowLight, isTrue);

      final idle = results.last;
      expect(idle.objectType, DuetDetectedObject.unknown);
      expect(idle.lensDirection, isNull);
      expect(idle.luminance, isNull);
      // A missing lowLight flag never reports a dark frame.
      expect(idle.isLowLight, isFalse);
    });
  });

  group('state transitions', () {
    test('maps both Android and iOS state vocabularies', () async {
      // Arm the FlutterApi handler.
      platform.captureEventStream.listen((_) {});

      const cases = <String, DuetRecordingState>{
        'uninitialized': DuetUninitialized(),
        'idle': DuetInitialized(),
        'initialized': DuetInitialized(),
        'preview': DuetPreviewing(),
        'previewing': DuetPreviewing(),
        'recording': DuetRecording(),
        'paused': DuetPaused(),
      };
      for (final entry in cases.entries) {
        await sendCaptureEvent(
          ApiCaptureEvent(type: 'stateChanged', stateName: entry.key),
        );
        expect(platform.state, entry.value, reason: entry.key);
      }
    });

    test(
      'non-lifecycle state names leave the cached state unchanged',
      () async {
        platform.captureEventStream.listen((_) {});
        await sendCaptureEvent(
          ApiCaptureEvent(type: 'stateChanged', stateName: 'recording'),
        );
        await sendCaptureEvent(
          ApiCaptureEvent(type: 'stateChanged', stateName: 'autoCapturing'),
        );

        expect(platform.state, const DuetRecording());
      },
    );

    test('commands transition state on success', () async {
      await platform.startPreview();
      expect(platform.state, const DuetPreviewing());

      await platform.startRecording();
      expect(platform.state, const DuetRecording());

      await platform.pauseRecording();
      expect(platform.state, const DuetPaused());

      await platform.resumeRecording();
      expect(platform.state, const DuetRecording());

      await platform.stopRecording();
      expect(platform.state, const DuetPreviewing());

      await platform.stopPreview();
      expect(platform.state, const DuetInitialized());
    });

    test(
      'a failed command rethrows but leaves the lifecycle state alone',
      () async {
        hostApi.error = PlatformException(
          code: 'no_camera',
          message: 'Camera not opened',
        );

        final before = platform.state;
        await expectLater(
          platform.startPreview(),
          throwsA(isA<PlatformException>()),
        );
        // A rejected command means the session was left exactly as it was;
        // only native CaptureError/StateChanged events move the lifecycle.
        expect(platform.state, before);
      },
    );

    test('an error event transitions to DuetError', () async {
      platform.captureEventStream.listen((_) {});
      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'error',
          message: 'Camera disconnected',
          code: DuetErrorCode.cameraDisconnected,
        ),
      );

      expect(
        platform.state,
        const DuetError(
          message: 'Camera disconnected',
          code: DuetErrorCode.cameraDisconnected,
        ),
      );
    });

    test('switchCamera passes the id through and keeps the state', () async {
      platform.captureEventStream.listen((_) {});
      await sendCaptureEvent(
        ApiCaptureEvent(type: 'stateChanged', stateName: 'preview'),
      );
      await platform.switchCamera('front_camera');
      expect(hostApi.calls, contains('switchCamera'));
      expect(hostApi.switchedCameraId, 'front_camera');
      // No state transition: previewing keeps previewing on the new camera.
      expect(platform.state, const DuetPreviewing());
    });

    test('a rejected switchCamera rethrows and keeps the state', () async {
      hostApi.error = PlatformException(
        code: 'unsupported',
        message: 'Cannot switch cameras while recording',
      );
      final before = platform.state;
      await expectLater(
        platform.switchCamera('front_camera'),
        throwsA(isA<PlatformException>()),
      );
      expect(platform.state, before);
    });

    test('informational error events reach listeners without clobbering '
        'the lifecycle state', () async {
      final events = <DuetCaptureEvent>[];
      final sub = platform.captureEventStream.listen(events.add);
      addTearDown(sub.cancel);
      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'stateChanged',
          stateName: 'recording',
        ),
      );
      expect(platform.state, const DuetRecording());

      // A healthy recording plus errors documented as non-fatal: torch
      // rejection, recorder info, a dual downgrade, a failed model load.
      for (final code in [
        DuetErrorCode.recordingInfo,
        DuetErrorCode.dualConfigurationDowngraded,
        DuetErrorCode.modelLoadFailed,
        DuetErrorCode.unsupported,
      ]) {
        await sendCaptureEvent(
          ApiCaptureEvent(type: 'error', message: 'note', code: code),
        );
      }
      await pumpEventQueue();

      // All events delivered, state still recording.
      expect(events.whereType<CaptureError>(), hasLength(4));
      expect(platform.state, const DuetRecording());
    });
  });

  group('stateStream', () {
    test('emits on change only', () async {
      final states = <DuetRecordingState>[];
      final sub = platform.stateStream.listen(states.add);
      addTearDown(sub.cancel);

      await sendCaptureEvent(
        ApiCaptureEvent(type: 'stateChanged', stateName: 'preview'),
      );
      // Same state again: no emission.
      await sendCaptureEvent(
        ApiCaptureEvent(type: 'stateChanged', stateName: 'previewing'),
      );
      await sendCaptureEvent(
        ApiCaptureEvent(type: 'stateChanged', stateName: 'recording'),
      );
      await platform.stopRecording();
      await pumpEventQueue();

      expect(states, const [
        DuetPreviewing(),
        DuetRecording(),
        DuetPreviewing(),
      ]);
    });

    test('emits DuetError on capture errors', () async {
      final states = <DuetRecordingState>[];
      final sub = platform.stateStream.listen(states.add);
      addTearDown(sub.cancel);

      await sendCaptureEvent(
        ApiCaptureEvent(type: 'error', message: 'boom', code: 'camera_error'),
      );
      await pumpEventQueue();

      expect(states, const [DuetError(message: 'boom', code: 'camera_error')]);
    });
  });

  group('malformed and unknown events', () {
    test(
      'videoFileReady without filePath emits a malformed_event error',
      () async {
        final events = <DuetCaptureEvent>[];
        final sub = platform.captureEventStream.listen(events.add);
        addTearDown(sub.cancel);

        await sendCaptureEvent(
          ApiCaptureEvent(type: 'videoFileReady', cameraId: 'cam0'),
        );
        await pumpEventQueue();

        expect(events, hasLength(1));
        final error = events.single as CaptureError;
        expect(error.code, DuetErrorCode.malformedEvent);
        expect(error.cameraId, 'cam0');
      },
    );

    test(
      'photoCaptured without cameraId emits a malformed_event error',
      () async {
        final events = <DuetCaptureEvent>[];
        final sub = platform.captureEventStream.listen(events.add);
        addTearDown(sub.cancel);

        await sendCaptureEvent(
          ApiCaptureEvent(type: 'photoCaptured', filePath: '/p.jpg'),
        );
        await pumpEventQueue();

        expect(events.single, isA<CaptureError>());
        expect(
          (events.single as CaptureError).code,
          DuetErrorCode.malformedEvent,
        );
      },
    );

    test(
      'stateChanged without stateName emits a malformed_event error',
      () async {
        final events = <DuetCaptureEvent>[];
        final sub = platform.captureEventStream.listen(events.add);
        addTearDown(sub.cancel);

        await sendCaptureEvent(ApiCaptureEvent(type: 'stateChanged'));
        await pumpEventQueue();

        expect(
          (events.single as CaptureError).code,
          DuetErrorCode.malformedEvent,
        );
      },
    );

    test('well-formed file events still map to their models', () async {
      final events = <DuetCaptureEvent>[];
      final sub = platform.captureEventStream.listen(events.add);
      addTearDown(sub.cancel);

      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'videoFileReady',
          filePath: '/v.mp4',
          cameraId: 'cam0',
        ),
      );
      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'photoCaptured',
          filePath: '/p.jpg',
          cameraId: 'cam1',
        ),
      );
      await pumpEventQueue();

      expect(events, const [
        VideoFileReady(filePath: '/v.mp4', cameraId: 'cam0'),
        PhotoCaptured(filePath: '/p.jpg', cameraId: 'cam1'),
      ]);
      // Thumbnail path (F3.5) rides along when native provides one.
      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'videoFileReady',
          filePath: '/v2.mp4',
          cameraId: 'cam0',
          thumbnailPath: '/v2.mp4.thumb.jpg',
        ),
      );
      await pumpEventQueue();
      expect(
        events.last,
        const VideoFileReady(
          filePath: '/v2.mp4',
          cameraId: 'cam0',
          thumbnailPath: '/v2.mp4.thumb.jpg',
        ),
      );
    });

    test('videoFileReady says whether the file holds sound', () async {
      final events = <DuetCaptureEvent>[];
      final sub = platform.captureEventStream.listen(events.add);
      addTearDown(sub.cancel);

      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'videoFileReady',
          filePath: '/front.mp4',
          cameraId: 'cam1',
          hasAudio: true,
        ),
      );
      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'videoFileReady',
          filePath: '/timelapse.mp4',
          cameraId: 'cam0',
          hasAudio: false,
        ),
      );
      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'videoFileReady',
          filePath: '/unknown.mp4',
          cameraId: 'cam0',
        ),
      );
      await pumpEventQueue();

      expect(events, const [
        VideoFileReady(
          filePath: '/front.mp4',
          cameraId: 'cam1',
          hasAudio: true,
        ),
        VideoFileReady(filePath: '/timelapse.mp4', cameraId: 'cam0'),
        VideoFileReady(filePath: '/unknown.mp4', cameraId: 'cam0'),
      ]);
      expect(
        const VideoFileReady(filePath: '/a.mp4', cameraId: 'c', hasAudio: true),
        isNot(const VideoFileReady(filePath: '/a.mp4', cameraId: 'c')),
      );
    });

    test('info events map to CaptureInfo (thermal notices etc.)', () async {
      final events = <DuetCaptureEvent>[];
      final sub = platform.captureEventStream.listen(events.add);
      addTearDown(sub.cancel);

      await sendCaptureEvent(
        ApiCaptureEvent(
          type: 'info',
          message: 'Thermal moderate — analysis skip x2',
        ),
      );
      // A message-less info event is malformed, not silently dropped.
      await sendCaptureEvent(ApiCaptureEvent(type: 'info'));
      await pumpEventQueue();

      expect(events, hasLength(2));
      expect(
        events.first,
        const CaptureInfo(message: 'Thermal moderate — analysis skip x2'),
      );
      expect(
        (events.last as CaptureError).code,
        DuetErrorCode.malformedEvent,
      );
    });

    test('unknown event types are dropped, not surfaced as errors', () async {
      final events = <DuetCaptureEvent>[];
      final sub = platform.captureEventStream.listen(events.add);
      addTearDown(sub.cancel);

      await sendCaptureEvent(ApiCaptureEvent(type: 'someFutureEventType'));
      await pumpEventQueue();

      expect(events, isEmpty);
      expect(platform.state, isA<DuetUninitialized>());
    });
  });

  group('queryDeviceCapabilities', () {
    test('carries supportsObjectDetection through from the host', () async {
      hostApi.supportsObjectDetection = true;
      final caps = await platform.queryDeviceCapabilities();
      expect(caps.supportsObjectDetection, isTrue);
    });

    test('maps a host that reports no runtime to false', () async {
      hostApi.supportsObjectDetection = false;
      final caps = await platform.queryDeviceCapabilities();
      expect(caps.supportsObjectDetection, isFalse);
    });

    test('treats an absent field as false rather than failing', () async {
      // The field is nullable on the wire so an older host still decodes;
      // "cannot report it" and "no" are the same state to an app.
      hostApi.supportsObjectDetection = null;
      final caps = await platform.queryDeviceCapabilities();
      expect(caps.supportsObjectDetection, isFalse);
    });
  });

  group('queryDeviceCapabilities concurrency (N4)', () {
    test('carries the reported limit and sets through', () async {
      hostApi
        ..maxConcurrentCameras = 2
        ..concurrentCameraSets = [
          ApiConcurrentCameraSet(cameraIds: ['0', '1']),
          ApiConcurrentCameraSet(cameraIds: ['0', '2']),
        ];
      final caps = await platform.queryDeviceCapabilities();

      expect(caps.maxConcurrentCameras, 2);
      expect(caps.supportsConcurrentCameras, isTrue);
      expect(caps.concurrentCameraSets, [
        ['0', '1'],
        ['0', '2'],
      ]);
    });

    test('a limit of 1 with cameras present is a valid answer', () async {
      // The Galaxy Tab Active5 Pro shape: three cameras, no concurrent
      // combination at all. This must NOT be mistaken for "no cameras".
      hostApi
        ..maxConcurrentCameras = 1
        ..concurrentCameraSets = []
        ..capsCameras = [
          ApiCameraDescription(
            id: '0',
            lensDirection: ApiLensDirection.back,
            sensorOrientation: 90,
          ),
          ApiCameraDescription(
            id: '1',
            lensDirection: ApiLensDirection.front,
            sensorOrientation: 270,
          ),
          ApiCameraDescription(
            id: '2',
            lensDirection: ApiLensDirection.front,
            sensorOrientation: 270,
          ),
        ];
      final caps = await platform.queryDeviceCapabilities();

      expect(caps.cameras, hasLength(3));
      expect(caps.maxConcurrentCameras, 1);
      expect(caps.supportsConcurrentCameras, isFalse);
      expect(caps.concurrentCameraSets, isEmpty);
      expect(caps.camerasFacing(DuetLensDirection.front), hasLength(2));
    });

    test(
      'an older host falls back to what dual implied, never below 1',
      () async {
        hostApi
          ..maxConcurrentCameras = null
          ..capsSupportsDual = true;
        expect(
          (await platform.queryDeviceCapabilities()).maxConcurrentCameras,
          2,
        );

        hostApi.capsSupportsDual = false;
        expect(
          (await platform.queryDeviceCapabilities()).maxConcurrentCameras,
          1,
        );
      },
    );

    test('absent sets decode as empty rather than failing', () async {
      hostApi.concurrentCameraSets = null;
      final caps = await platform.queryDeviceCapabilities();
      expect(caps.concurrentCameraSets, isEmpty);
    });
  });

  group('dispose', () {
    test('resets state and calls disposeCamera', () async {
      await platform.startPreview();
      await platform.dispose();

      expect(hostApi.calls, contains('disposeCamera'));
      expect(platform.state, isA<DuetUninitialized>());
    });
  });
}
