import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const second = Duration(seconds: 1);

  test('copyWith with no arguments returns an equal config', () {
    const analysis = DuetFrameAnalysisConfig(modelPath: '/m.tflite');
    const stream = DuetStreamConfig(duration: second);
    const actions = DuetDetectionActions(photoJpegQuality: 80);
    const resolution = DuetResolutionConfig(fps: 60);

    expect(analysis.copyWith(), analysis);
    expect(stream.copyWith(), stream);
    expect(actions.copyWith(), actions);
    expect(resolution.copyWith(), resolution);
  });

  test('stream and resolution configs replace and clear fields', () {
    final stream = const DuetStreamConfig(duration: second).copyWith(
      fps: 10,
      jpegQuality: 50,
      maxWidth: 320,
      duration: () => null,
      camera: () => DuetDetectionCamera.front,
    );
    final resolution = const DuetResolutionConfig().copyWith(
      preset: DuetResolutionPreset.hd720,
      fps: 60,
      stabilization: DuetStabilizationMode.off,
    );

    expect(stream.fps, 10);
    expect(stream.duration, isNull);
    expect(stream.camera, DuetDetectionCamera.front);
    expect(resolution.preset, DuetResolutionPreset.hd720);
    expect(resolution.stabilization, DuetStabilizationMode.off);
  });

  test('detection actions replace and clear fields', () {
    final actions = const DuetDetectionActions(photoJpegQuality: 80).copyWith(
      takePhoto: true,
      startRecording: true,
      startStreaming: true,
      photoOutputDirectory: () => '/photos',
      videoOutputDirectory: () => '/videos',
      recordingDuration: () => second,
      photoJpegQuality: () => null,
      photoInterval: () => second,
      maxRecordingDuration: () => second,
      videoBitrate: () => 2000000,
    );

    expect(actions.takePhoto, isTrue);
    expect(actions.photoOutputDirectory, '/photos');
    expect(actions.photoJpegQuality, isNull);
    expect(actions.videoBitrate, 2000000);
  });

  test('analysis config replaces and clears fields', () {
    final config = const DuetFrameAnalysisConfig(modelPath: '/m').copyWith(
      skipFrames: 1,
      enableHumanDetection: true,
      motionThreshold: 0.1,
      motionDeadZone: 10,
      modelPath: () => null,
      detectionThreshold: 0.6,
      actions: const DuetDetectionActions(takePhoto: true),
      perClassActions: const {},
      debounce: second,
      stream: const DuetStreamConfig(fps: 2),
      camera: () => DuetDetectionCamera.both,
      allowedObjects: const {DuetDetectedObject.person},
      consecutiveHits: 2,
      lowLightThreshold: 0.2,
      preferredDelegate: () => 'cpu',
      analysisLoadTarget: () => 0.5,
      maxDetections: 8,
      analysisThreads: () => 2,
      modelOnMotionOnly: true,
      modelKeepAlive: second,
      powerProfile: () => DuetPowerProfile.eco,
      analysisDutyCycle: () =>
          const DuetAnalysisDutyCycle(on: second, off: second),
      suspendWhenIdle: true,
    );

    expect(config.modelPath, isNull);
    expect(config.camera, DuetDetectionCamera.both);
    expect(config.preferredDelegate, 'cpu');
    expect(config.powerProfile, DuetPowerProfile.eco);
    expect(config.suspendWhenIdle, isTrue);
  });
}
