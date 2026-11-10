/// Hardware regression tests for two session races that only a real
/// camera can show, because both depend on Camera2 callbacks arriving
/// after the next command has already been queued.
///
/// Run with the same permission-granting wrapper as the smoke test:
///
///   flutter test integration_test/session_races_test.dart -d device
library;

import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _settle = Duration(seconds: 15);

Future<String> _backCameraId(DuetMedia media) async {
  final caps = await media.queryDeviceCapabilities();
  final back = caps.backCamera ?? caps.cameras.first;
  return back.id;
}

/// Initializes [media] on [cameraId] and waits for the real previewing
/// state, so a denied permission fails here with a clear reason.
Future<void> _preview(DuetMedia media, String cameraId) async {
  await media.initialize(mode: SingleCameraMode(cameraId: cameraId));
  final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
  await media.startPreview();
  await previewing.timeout(_settle);
  await Future<void>.delayed(const Duration(seconds: 1));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Starting the frame stream adds a camera output, which rebuilds the
  /// capture session. When that rebuild is queued before the recording
  /// session has finished configuring, it must rebuild the RECORDING
  /// session, not replace it with a preview and drop the recording.
  testWidgets('a recording survives streaming started right after it', (
    tester,
  ) async {
    final media = DuetMedia();
    final errors = <CaptureError>[];
    final subscription = media.errorStream.listen(errors.add);
    addTearDown(subscription.cancel);
    await _preview(media, await _backCameraId(media));

    await media.startRecording(audioEnabled: false);
    await media.startStreaming();
    await Future<void>.delayed(const Duration(seconds: 3));
    final video = await media.stopRecordingAndAwaitFile(timeout: _settle);
    await media.stopStreaming();
    await media.dispose();

    expect(File(video.filePath).lengthSync(), greaterThan(50 * 1024));
    expect(errors.map((e) => '${e.code}: ${e.message}'), isEmpty);
  });

  /// A dispose that lands while the camera is still opening must not
  /// leave that open to bind itself to the released session. The next
  /// session has to come up and capture normally.
  testWidgets('dispose during an open leaves the camera reusable', (
    tester,
  ) async {
    final media = DuetMedia();
    final cameraId = await _backCameraId(media);
    final errors = <CaptureError>[];
    final subscription = media.errorStream.listen(errors.add);
    addTearDown(subscription.cancel);

    await media.initialize(mode: SingleCameraMode(cameraId: cameraId));
    await media.startPreview();
    await media.dispose();

    await _preview(media, cameraId);
    final photo = await media.takePicture();
    await media.dispose();

    expect(File(photo).lengthSync(), greaterThan(10 * 1024));
    expect(errors.map((e) => '${e.code}: ${e.message}'), isEmpty);
  });
}
