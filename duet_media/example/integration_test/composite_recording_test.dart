/// Records both cameras into one video in every layout and compares the poster
/// frame with a photo of the main camera: the video has to be upright, and
/// nothing in it may be stretched. Skipped without two cameras at once.
///
/// Turn the phone before the test to check a sideways recording. With
/// `--dart-define=KEEP=true` the videos go to the gallery, to look at them.
library;

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/picture_parts.dart';
import 'support/small_picture.dart';

const _keep = bool.fromEnvironment('KEEP');

/// Two pictures of one scene differ by less, a turned one by far more.
const _sameScene = 15;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a composite video is upright', (tester) async {
    final media = DuetMedia();
    addTearDown(media.dispose);
    final caps = await media.queryDeviceCapabilities();
    final front = caps.frontCamera;
    final back = caps.backCamera;
    if (!caps.supportsDualCamera || front == null || back == null) {
      return markTestSkipped('no two cameras at once');
    }
    await media.initialize(
      mode: DualCameraMode(frontCameraId: front.id, backCameraId: back.id),
    );
    final previewing = media.stateStream.firstWhere((s) => s is DuetPreviewing);
    await media.startPreview();
    await previewing.timeout(const Duration(seconds: 20));
    await Future<void>.delayed(const Duration(seconds: 2));
    final photo = await SmallPicture.read(
      await media.takePicture(cameraId: back.id),
    );

    for (final layout in DuetCompositeLayout.values) {
      await media.startRecording(
        composite: DuetCompositeConfig(layout: layout),
      );
      await Future<void>.delayed(const Duration(seconds: 4));
      final video = await media.stopRecordingAndAwaitFile();
      if (_keep) await media.saveToGallery(video.filePath, album: 'composite');
      final poster = await SmallPicture.read(video.thumbnailPath!);
      final parts = PictureParts.of(layout, isTall: poster.isTall);
      final difference = poster.differenceTo(
        photo,
        part: parts.video,
        otherPart: parts.photo,
      );
      debugPrint(
        'COMPOSITE|${layout.name}|photo=${photo.size}|video=${poster.size}|'
        'difference=${difference.toStringAsFixed(1)}',
      );
      expect(poster.isTall, photo.isTall);
      expect(difference, lessThan(_sameScene));
    }
  });
}
