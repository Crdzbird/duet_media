/// Drives the plugin through one complete session: preview, photo, recording
/// with a thumbnail, gallery, camera switch and dispose.
///
/// `tools/hardware_smoke.sh` grants the permissions and runs it. Steps the
/// device has no hardware for are skipped.
library;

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

    final events = <DuetCaptureEvent>[];
    final sub = media.captureEventStream.listen(events.add);
    addTearDown(sub.cancel);

    final ids = await media.initialize(
      mode: SingleCameraMode(cameraId: back.id),
    );
    expect(ids.primary, greaterThanOrEqualTo(0));
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw StateError(
        'camera never reached previewing - check that CAMERA permission is '
        'granted (tools/hardware_smoke.sh grants it while the test runs)',
      ),
    );
    await Future<void>.delayed(const Duration(seconds: 1));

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

    if (Platform.isAndroid) {
      final galleryId = await media.saveToGallery(
        video.filePath,
        album: 'DuetMediaSmoke',
      );
      expect(
        galleryId,
        anyOf(startsWith('content://'), startsWith('file://')),
        reason: 'Android 10 and newer give a content URI, older ones a file',
      );
    }

    if (front != null) {
      await media.switchCamera(front.id);
      await media.switchCamera(back.id);
    }

    await media.dispose();

    final errors = events.whereType<CaptureError>().where(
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
