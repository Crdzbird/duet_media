// Hardware smoke test (roadmap F4.5): drives the REAL plugin on a
// physical device through the lifecycle this project has repeatedly
// seen break only on hardware — init, preview, photo, record (with
// thumbnail + gallery save), switch, dispose.
//
// Run via tools/hardware_smoke.sh (grants camera/mic permissions with
// adb first) or:
//
//   flutter test integration_test/hardware_smoke_test.dart -d <device>
//
// The test is capability-aware: steps without hardware support (front
// camera, gallery) are skipped, never failed.
import 'dart:async';
import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('init -> preview -> photo -> record -> switch -> dispose', (
    tester,
  ) async {
    final media = DuetMedia();

    final caps = await media.queryDeviceCapabilities();
    expect(
      caps.cameras,
      isNotEmpty,
      reason: 'device must expose at least one camera',
    );
    final back = caps.cameras.firstWhere(
      (c) => c.lensDirection == DuetLensDirection.back,
      orElse: () => caps.cameras.first,
    );
    final front = caps.cameras
        .where((c) => c.lensDirection == DuetLensDirection.front)
        .firstOrNull;

    // Collect capture events for the whole run.
    final events = <DuetCaptureEvent>[];
    final sub = media.captureEventStream.listen(events.add);
    addTearDown(sub.cancel);

    // --- init + preview ---
    final ids = await media.initialize(
      mode: SingleCameraMode(cameraId: back.id),
    );
    expect(ids.primary, greaterThanOrEqualTo(0));
    // Subscribe BEFORE starting: the state can land before the await.
    // Waiting for the real 'previewing' state instead of a blind delay
    // is what keeps this honest — a denied camera permission or a slow
    // open surfaces here, with a clear reason, rather than as a
    // confusing "Camera not ready" at the first capture.
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw StateError(
        'camera never reached previewing — check that CAMERA permission is '
        'granted (tools/hardware_smoke.sh grants it while the test runs)',
      ),
    );
    // Brief settle for 3A convergence before the first capture.
    await Future<void>.delayed(const Duration(seconds: 1));

    // --- photo ---
    final photoPath = await media.takePicture();
    expect(
      File(photoPath).existsSync(),
      isTrue,
      reason: 'takePicture must return an existing JPEG',
    );
    expect(
      File(photoPath).lengthSync(),
      greaterThan(10 * 1024),
      reason: 'photo suspiciously small',
    );

    // --- record 3 s, expect a playable file + poster thumbnail ---
    final videoReady = Completer<VideoFileReady>();
    final videoSub = media.captureEventStream.listen((e) {
      if (e is VideoFileReady && !videoReady.isCompleted) {
        videoReady.complete(e);
      }
    });
    addTearDown(videoSub.cancel);
    await media.startRecording(audioEnabled: false);
    await Future<void>.delayed(const Duration(seconds: 3));
    await media.stopRecording();
    final video = await videoReady.future.timeout(const Duration(seconds: 15));
    expect(File(video.filePath).existsSync(), isTrue);
    expect(File(video.filePath).lengthSync(), greaterThan(50 * 1024));
    expect(
      video.thumbnailPath,
      isNotNull,
      reason: 'finalized recordings ship a poster frame',
    );
    expect(File(video.thumbnailPath!).existsSync(), isTrue);

    // --- gallery save (Android scoped MediaStore / iOS PhotoKit) ---
    if (Platform.isAndroid) {
      final galleryId = await media.saveToGallery(
        video.filePath,
        album: 'DuetMediaSmoke',
      );
      expect(
        galleryId,
        startsWith('content://'),
        reason: 'scoped save must return a content URI',
      );
    }

    // --- in-place camera switch (front hardware permitting) ---
    if (front != null) {
      await media.switchCamera(front.id);
      // The future resolves on the NEW camera's first frame, so the
      // switch is complete here by contract.
      await media.switchCamera(back.id);
    }

    // --- teardown; resolves only after full native teardown (P3.1) ---
    await media.dispose();

    final errors = events.whereType<CaptureError>().where(
      // Permission prompts on first-ever runs can surface benign
      // informational codes; a smoke failure is a lifecycle error.
      (e) => e.code != DuetErrorCode.recordingInfo,
    );
    expect(
      errors,
      isEmpty,
      reason:
          'no capture errors expected during the smoke: '
          '${errors.map((e) => '${e.code}: ${e.message}').join('; ')}',
    );
  });
}
