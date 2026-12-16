/// Device check that every recorded file carries the microphone sound.
///
/// Records with each Android engine and reads the finished files with
/// `MediaExtractor` through the example-only `RecordingSoundProbe`, so
/// the files are judged apart from what the plugin reports about them.
/// Also records two microphone streams at once, which is what dual camera
/// recording does on Android, and runs a real dual recording where the
/// device can open two cameras. Grant the camera and microphone
/// permissions while it runs, as tools/hardware_smoke.sh does.
library;

import 'dart:async';
import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _probe = MethodChannel('duet_media_example/recording_sound');
const _settle = Duration(seconds: 15);
const _take = Duration(seconds: 4);

/// The previewing state arrives when the command returns, before the
/// camera has opened; recording earlier fails with no_camera.
const _open = Duration(seconds: 3);

Future<Map<Object?, Object?>> _inspect(String path) async =>
    (await _probe.invokeMethod<Map<Object?, Object?>>('inspect', {
      'path': path,
    }))!;

int _int(Map<Object?, Object?> facts, String key) => facts[key]! as int;

/// Expects one audio track with samples whose sound covers the picture
/// and lasts no longer than the take, [takeMs] of wall clock.
void _expectSound(Map<Object?, Object?> facts, String name, int takeMs) {
  debugPrint('SOUND_RESULT|$name|$facts');
  expect(
    (facts['mimes']! as List<Object?>).whereType<String>().where(
      (m) => m.startsWith('audio/'),
    ),
    hasLength(1),
    reason: '$name has one audio track: $facts',
  );
  expect(_int(facts, 'audioSamples'), greaterThan(40), reason: '$name: $facts');
  final sound = _int(facts, 'audioDurationMs');
  expect(sound, lessThan(takeMs + 1000), reason: '$name: $facts');
  expect(
    sound,
    greaterThan(_int(facts, 'videoDurationMs') - 500),
    reason: '$name sound covers its picture: $facts',
  );
}

Future<VideoFileReady> _record(
  DuetMedia media, {
  DuetRecordingEngine engine = DuetRecordingEngine.mediaRecorder,
  bool audioEnabled = true,
  bool pause = false,
}) async {
  final events = <DuetCaptureEvent>[];
  final watch = media.captureEventStream.listen(events.add);
  addTearDown(watch.cancel);
  final recording = _nativeRecording(media);
  await media.startRecording(engine: engine, audioEnabled: audioEnabled);
  await recording.timeout(
    _settle,
    onTimeout: () => throw StateError('recording never started: $events'),
  );
  await Future<void>.delayed(_take);
  if (pause) {
    await media.pauseRecording();
    await Future<void>.delayed(const Duration(seconds: 1));
    await media.resumeRecording();
    await Future<void>.delayed(_take);
  }
  return await media
      .stopRecordingAndAwaitFile(timeout: _settle)
      .onError<TimeoutException>(
        (error, stack) => throw StateError('no file arrived: $events'),
      );
}

/// Completes when native reports the recorders running. The Dart state
/// turns to recording as soon as the command returns, while a dual
/// recording starts only after both camera sessions reconfigure.
Future<void> _nativeRecording(DuetMedia media) => media.captureEventStream
    .firstWhere((e) => e is StateChanged && e.stateName == 'recording');

Future<DuetMedia> _openBack() async {
  final media = DuetMedia();
  final caps = await media.queryDeviceCapabilities();
  final back = caps.backCamera ?? caps.cameras.first;
  await media.initialize(
    mode: SingleCameraMode(cameraId: back.id),
    primaryResolution: const DuetResolutionConfig(
      preset: DuetResolutionPreset.hd720,
    ),
  );
  final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
  await media.startPreview();
  await previewing.timeout(_settle);
  await Future<void>.delayed(_open);
  return media;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('two microphone recorders of one app both get sound', (
    tester,
  ) async {
    final report = (await _probe.invokeMethod<Map<Object?, Object?>>(
      'concurrentMicrophone',
      {'durationMs': 4000},
    ))!;
    final files = (report['files']! as List<Object?>)
        .cast<Map<Object?, Object?>>();
    _expectSound(files[0], 'first recorder', 4000);
    _expectSound(files[1], 'second recorder', 4000);
    expect(report['silenced'], [false, false], reason: '$report');
  }, skip: !Platform.isAndroid);

  for (final engine in DuetRecordingEngine.values) {
    testWidgets('a ${engine.name} recording carries the sound', (
      tester,
    ) async {
      final media = await _openBack();
      addTearDown(media.dispose);
      final video = await _record(media, engine: engine);
      expect(video.hasAudio, isTrue, reason: '${engine.name} reports sound');
      _expectSound(
        await _inspect(video.filePath),
        engine.name,
        _take.inMilliseconds,
      );
    }, skip: !Platform.isAndroid);

    testWidgets('a paused ${engine.name} recording keeps the sound', (
      tester,
    ) async {
      final media = await _openBack();
      addTearDown(media.dispose);
      final video = await _record(media, engine: engine, pause: true);
      expect(video.hasAudio, isTrue, reason: '${engine.name} paused');
      _expectSound(
        await _inspect(video.filePath),
        '${engine.name} paused',
        _take.inMilliseconds * 2,
      );
    }, skip: !Platform.isAndroid);
  }

  testWidgets('a recording with sound turned off has no audio track', (
    tester,
  ) async {
    final media = await _openBack();
    addTearDown(media.dispose);
    final video = await _record(media, audioEnabled: false);
    expect(video.hasAudio, isFalse);
    final facts = await _inspect(video.filePath);
    expect(
      (facts['mimes']! as List<Object?>).whereType<String>().where(
        (m) => m.startsWith('audio/'),
      ),
      isEmpty,
    );
  }, skip: !Platform.isAndroid);

  testWidgets('both files of a dual recording carry the sound', (
    tester,
  ) async {
    final media = DuetMedia();
    final caps = await media.queryDeviceCapabilities();
    final front = caps.frontCamera;
    final back = caps.backCamera;
    if (!caps.supportsDualCamera || front == null || back == null) {
      markTestSkipped('this device cannot open two cameras at once');
      return;
    }
    addTearDown(media.dispose);
    await media.initialize(
      mode: DualCameraMode(frontCameraId: front.id, backCameraId: back.id),
    );
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(_settle);
    await Future<void>.delayed(_open);
    final recording = _nativeRecording(media);
    await media.startRecording();
    await recording.timeout(_settle);
    await Future<void>.delayed(_take);
    final files = await media.stopRecordingAndAwaitFiles(
      count: 2,
      timeout: _settle,
    );
    expect(files.map((f) => f.hasAudio), [true, true]);
    for (final file in files) {
      _expectSound(
        await _inspect(file.filePath),
        'camera ${file.cameraId}',
        _take.inMilliseconds,
      );
    }
  }, skip: !Platform.isAndroid);
}
