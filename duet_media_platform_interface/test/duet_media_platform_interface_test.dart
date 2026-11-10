import 'dart:async';

import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

class DuetMediaMock extends DuetMediaPlatform {
  @override
  Stream<DuetCaptureEvent> get captureEventStream => const Stream.empty();

  @override
  Future<void> dispose() async {}

  @override
  Future<DuetTextureIds> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
  }) async => const DuetTextureIds(primary: 1);

  @override
  Future<void> pauseRecording() async {}

  @override
  Future<DuetDeviceCapabilities> queryDeviceCapabilities() async =>
      const DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [],
      );

  @override
  Future<void> resumeRecording() async {}

  @override
  Future<void> startAutoCapture(DuetPhotoCaptureConfig config) async {}

  @override
  Future<void> startPreview() async {}

  @override
  Future<void> startRecording({
    String? outputDirectory,
    int? videoBitrate,
    Duration? maxDuration,
    bool audioEnabled = true,
    DuetVideoCodec codec = DuetVideoCodec.h264,
    DuetRecordingEngine engine = DuetRecordingEngine.mediaRecorder,
    double? timelapseSpeed,
    DuetCompositeConfig? composite,
    DuetBackgroundRecording? background,
  }) async {}

  @override
  Future<void> setAnalysisSuspended({required bool suspended}) async {}

  @override
  DuetRecordingState get state => const DuetUninitialized();

  @override
  Future<void> stopAutoCapture() async {}

  @override
  Future<void> stopPreview() async {}

  @override
  Future<void> stopRecording() async {}

  @override
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) async => '/mock/photo.jpg';

  @override
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]) async {}

  @override
  Future<void> stopFrameAnalysis() async {}

  @override
  Stream<DuetAnalysisResult> get analysisStream => const Stream.empty();

  @override
  Future<void> startStreaming([
    DuetStreamConfig config = const DuetStreamConfig(),
  ]) async {}

  @override
  Future<void> stopStreaming() async {}

  @override
  Future<void> setTorch(bool enabled, {String? cameraId}) async {}

  @override
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp}) async {}

  @override
  Future<void> setFocusPoint(Offset? point, {String? cameraId}) async {}

  @override
  Future<void> setExposurePoint(Offset? point, {String? cameraId}) async {}

  @override
  Stream<DuetStreamFrame> get streamFrameStream => const Stream.empty();

  @override
  Stream<int> get deviceRotationStream => const Stream.empty();

  @override
  Stream<DuetRecordingState> get stateStream => const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('DuetMediaPlatformInterface', () {
    late DuetMediaPlatform duetMediaPlatform;

    /// The platform instance is a process-wide global. Restoring it keeps
    /// other suites honest when every test file runs in one isolate, which
    /// is how `very_good test --optimization` runs them in CI.
    late DuetMediaPlatform previousPlatform;

    setUp(() {
      previousPlatform = DuetMediaPlatform.instance;
      duetMediaPlatform = DuetMediaMock();
      DuetMediaPlatform.instance = duetMediaPlatform;
    });

    tearDown(() => DuetMediaPlatform.instance = previousPlatform);

    group('queryDeviceCapabilities', () {
      test('returns capabilities', () async {
        final caps = await DuetMediaPlatform.instance.queryDeviceCapabilities();
        expect(caps.supportsDualCamera, isFalse);
        expect(caps.cameras, isEmpty);
      });
    });

    group('state', () {
      test('returns current state', () {
        expect(
          DuetMediaPlatform.instance.state,
          isA<DuetUninitialized>(),
        );
      });
    });

    group('takePicture', () {
      test('returns file path', () async {
        final path = await DuetMediaPlatform.instance.takePicture();
        expect(path, '/mock/photo.jpg');
      });
    });
  });
}
