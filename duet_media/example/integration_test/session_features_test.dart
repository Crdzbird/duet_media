/// Runs every feature of a camera session once, in single and in dual mode, on
/// a real camera stream. It is the safety net for changes to the sessions: the
/// two modes share most of their code and must behave the same.
///
/// tools/device_tests.sh -d emulator-5580 session_features
library;

import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/detection_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _settle = Duration(seconds: 15);

typedef _Session = ({DuetMedia media, List<String> ids, List<String> errors});

/// Starts a preview in [dual] or single mode, or returns null when the device
/// cannot run two cameras.
Future<_Session?> _open({required bool dual}) async {
  final media = DuetMedia();
  addTearDown(media.dispose);
  final caps = await media.queryDeviceCapabilities();
  final front = caps.frontCamera;
  final back = caps.backCamera ?? caps.cameras.first;
  if (dual && (!caps.supportsDualCamera || front == null)) {
    markTestSkipped('this device cannot open two cameras at once');
    return null;
  }
  final errors = <String>[];
  final subscription = media.errorStream.listen(
    (e) => errors.add('${e.code}: ${e.message}'),
  );
  addTearDown(subscription.cancel);
  await media.initialize(
    mode: dual
        ? DualCameraMode(frontCameraId: front!.id, backCameraId: back.id)
        : SingleCameraMode(cameraId: back.id),
  );
  await _preview(media);
  await Future<void>.delayed(const Duration(seconds: 1));
  return (media: media, ids: [back.id, if (dual) front!.id], errors: errors);
}

Future<void> _preview(DuetMedia media) async {
  final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
  await media.startPreview();
  await previewing.timeout(_settle);
}

int _size(String path) => File(path).lengthSync();

/// The codes of [errors]. A call that fails on purpose is in the stream too, a
/// moment after it throws.
Future<List<String>> _codes(List<String> errors) async {
  await Future<void>.delayed(const Duration(milliseconds: 100));
  return [for (final error in errors) error.split(':').first];
}

Matcher _platformError(String code) =>
    isA<PlatformException>().having((e) => e.code, 'code', code);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final dual in [false, true]) {
    final mode = dual ? 'dual' : 'single';

    testWidgets('$mode: photos', (tester) async {
      final session = await _open(dual: dual);
      if (session == null) return;
      final (:media, :ids, :errors) = session;

      for (final id in ids) {
        final path = await media.takePicture(cameraId: id, jpegQuality: 80);
        expect(path, contains('_$id.jpg'));
        expect(_size(path), greaterThan(1000));
      }
      final first = media.takePicture();
      final second = media.takePicture();
      await expectLater(second, throwsA(isA<PlatformException>()));
      expect(_size(await first), greaterThan(1000));
      await expectLater(
        media.takePicture(cameraId: 'none'),
        dual ? throwsA(isA<PlatformException>()) : completes,
      );
      expect(await _codes(errors), [
        DuetErrorCode.photoCaptureFailed,
        if (dual) DuetErrorCode.invalidCameraId,
      ]);
    });

    testWidgets('$mode: automatic photos', (tester) async {
      final session = await _open(dual: dual);
      if (session == null) return;
      final (:media, ids: _, :errors) = session;

      for (final config in const [
        TimedPhotoCapture(interval: Duration(milliseconds: 700)),
        FrameIntervalPhotoCapture(frameCount: 15),
      ]) {
        final photos = media.photoStream.take(2).toList();
        await media.startAutoCapture(config);
        expect(await photos.timeout(_settle), hasLength(2));
        await media.stopAutoCapture();
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      expect(errors, isEmpty);
    });

    testWidgets('$mode: controls', (tester) async {
      final session = await _open(dual: dual);
      if (session == null) return;
      final (:media, :ids, :errors) = session;

      for (final id in [null, ...ids]) {
        await media.setZoom(2, cameraId: id);
        await media.setZoom(
          1,
          cameraId: id,
          ramp: const Duration(milliseconds: 300),
        );
        await media.setExposureOffset(1, cameraId: id);
        await media.setExposureMode(DuetExposureMode.locked, cameraId: id);
        await media.setExposureMode(DuetExposureMode.auto, cameraId: id);
        await media.setFocusMode(DuetFocusMode.locked, cameraId: id);
        await media.setFocusMode(DuetFocusMode.auto, cameraId: id);
        await media.setFocusPoint(const Offset(0.2, 0.8), cameraId: id);
        await media.setFocusPoint(null, cameraId: id);
        await media.setExposurePoint(const Offset(0.8, 0.2), cameraId: id);
        await media.setExposurePoint(null, cameraId: id);
      }
      await expectLater(
        media.setZoom(2, cameraId: 'none'),
        throwsA(_platformError('invalid_camera_id')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(_size(await media.takePicture()), greaterThan(1000));
      expect(await _codes(errors), [DuetErrorCode.invalidCameraId]);
    });

    testWidgets('$mode: pause, photo and stop of a recording', (tester) async {
      final session = await _open(dual: dual);
      if (session == null) return;
      final (:media, :ids, :errors) = session;

      await media.startRecording(audioEnabled: false);
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(_size(await media.takePicture()), greaterThan(1000));
      await media.pauseRecording();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await media.resumeRecording();
      await Future<void>.delayed(const Duration(seconds: 1));
      final files = await media.stopRecordingAndAwaitFiles(
        count: ids.length,
        timeout: _settle,
      );
      expect(files.map((f) => f.cameraId).toSet(), ids.toSet());
      for (final file in files) {
        expect(_size(file.filePath), greaterThan(20 * 1024));
      }

      final limited = media.videoFileStream.take(ids.length).toList();
      await media.startRecording(
        audioEnabled: false,
        maxDuration: const Duration(seconds: 2),
      );
      expect(await limited.timeout(_settle), hasLength(ids.length));
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(_size(await media.takePicture()), greaterThan(1000));
      expect(errors, isEmpty);
    });

    testWidgets('$mode: a detection takes a photo, records and streams', (
      tester,
    ) async {
      final session = await _open(dual: dual);
      if (session == null) return;
      final (:media, :ids, :errors) = session;

      final photo = media.photoStream.first;
      final videos = media.videoFileStream.take(ids.length).toList();
      final frame = media.streamFrameStream.first;
      await media.startFrameAnalysis(
        DuetFrameAnalysisConfig(
          modelPath: await DetectionModel(onStatus: (_) {}).path(),
          detectionThreshold: 0.01,
          debounce: const Duration(milliseconds: 500),
          camera: dual ? DuetDetectionCamera.both : null,
          actions: const DuetDetectionActions(
            takePhoto: true,
            startRecording: true,
            startStreaming: true,
            recordingDuration: Duration(seconds: 1),
            maxRecordingDuration: Duration(seconds: 3),
          ),
        ),
      );
      expect(_size((await photo.timeout(_settle)).filePath), greaterThan(1000));
      expect((await frame.timeout(_settle)).jpegBytes, isNotEmpty);
      expect(await videos.timeout(_settle), hasLength(ids.length));
      final stats = await media.getPerfStats();
      expect(stats.map((s) => s.cameraId).toSet(), ids.toSet());
      await media.stopFrameAnalysis();
      await media.stopStreaming();
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(errors, isEmpty);
    });

    testWidgets('$mode: the preview stops and starts again', (tester) async {
      final session = await _open(dual: dual);
      if (session == null) return;
      final (:media, :ids, :errors) = session;

      await media.stopPreview();
      await expectLater(media.takePicture(), throwsA(isA<PlatformException>()));
      await _preview(media);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(_size(await media.takePicture()), greaterThan(1000));
      if (dual) {
        await expectLater(
          media.switchCamera(ids.last),
          throwsA(_platformError('unsupported')),
        );
      }
      expect(await _codes(errors), [
        DuetErrorCode.noCamera,
        if (dual) DuetErrorCode.unsupported,
      ]);
    });
  }

  for (final layout in DuetCompositeLayout.values) {
    testWidgets('dual: both cameras in one video, ${layout.name}', (
      tester,
    ) async {
      final session = await _open(dual: true);
      if (session == null) return;
      final (:media, ids: _, :errors) = session;

      await media.startRecording(
        audioEnabled: false,
        composite: DuetCompositeConfig(layout: layout),
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      final file = await media.stopRecordingAndAwaitFile(timeout: _settle);
      expect(_size(file.filePath), greaterThan(20 * 1024));
      expect(errors, isEmpty);
    });
  }
}
