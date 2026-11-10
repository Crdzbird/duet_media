import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_host_api.dart';
import 'support/native_events.dart';
import 'support/real_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeHostApi host;
  late DuetMedia media;

  setUp(() {
    host = FakeHostApi();
    media = realMedia(host);
  });

  test('returns both files of a dual recording', () async {
    final pending = media.stopRecordingAndAwaitFiles(count: 2);
    await sendVideoFile('/back.mp4', 'back');
    await sendVideoFile('/front.mp4', 'front');

    final files = await pending;
    expect(files.map((f) => f.cameraId), ['back', 'front']);
  });

  test('the single-file variant returns the first file', () async {
    final pending = media.stopRecordingAndAwaitFile();
    await sendVideoFile('/back.mp4', 'back');

    expect((await pending).filePath, '/back.mp4');
  });

  test('times out when fewer files arrive than requested', () async {
    final pending = media.stopRecordingAndAwaitFiles(
      count: 2,
      timeout: const Duration(milliseconds: 20),
    );
    await sendVideoFile('/back.mp4', 'back');

    await expectLater(pending, throwsA(isA<TimeoutException>()));
  });

  /// An unhandled error in the zone fails a flutter_test test, so waiting
  /// past the timeout is what proves nothing is left behind.
  test('a rejected stop leaves no pending timeout behind', () async {
    host.stopRecordingError = PlatformException(code: 'no_recording');

    await expectLater(
      media.stopRecordingAndAwaitFile(
        timeout: const Duration(milliseconds: 20),
      ),
      throwsA(isA<PlatformException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
  });
}
