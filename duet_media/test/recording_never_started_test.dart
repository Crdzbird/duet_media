import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_host_api.dart';
import 'support/native_events.dart';
import 'support/real_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DuetMedia media;

  setUp(() => media = realMedia(FakeHostApi()));
  tearDown(() => media.dispose());

  Matcher failsWith(String code) => throwsA(
    isA<PlatformException>()
        .having((error) => error.code, 'code', code)
        .having((error) => error.message, 'message', code),
  );

  Future<void> stopTimesOut() => expectLater(
    media.stopRecordingAndAwaitFile(timeout: const Duration(milliseconds: 20)),
    throwsA(isA<TimeoutException>()),
  );

  for (final code in [
    DuetErrorCode.recordingError,
    DuetErrorCode.sessionError,
    DuetErrorCode.noCamera,
    DuetErrorCode.recordingStartFailed,
  ]) {
    test('a start refused with $code fails the stop at once', () async {
      await media.startRecording();
      await sendCaptureError(code);
      await sendState('previewing');
      await expectLater(media.stopRecordingAndAwaitFile(), failsWith(code));
    });
  }

  test('the refusal can also come after the stop', () async {
    await media.startRecording();
    final failure = expectLater(
      media.stopRecordingAndAwaitFile(),
      failsWith(DuetErrorCode.sessionError),
    );
    await sendCaptureError(DuetErrorCode.sessionError);
    await failure;
  });

  test('an error while it records does not hide the file', () async {
    await media.startRecording();
    await sendState('recording');
    await sendCaptureError(DuetErrorCode.recordingError);
    final pending = media.stopRecordingAndAwaitFile();
    await sendVideoFile('/back.mp4', 'back');
    expect((await pending).filePath, '/back.mp4');
  });

  test('a second start does not hide the file of the first', () async {
    await media.startRecording();
    await sendState('recording');
    await media.startRecording();
    await sendCaptureError(DuetErrorCode.recordingError);
    final pending = media.stopRecordingAndAwaitFile();
    await sendVideoFile('/back.mp4', 'back');
    expect((await pending).filePath, '/back.mp4');
  });

  test('an unrelated error is no reason', () async {
    await media.startRecording();
    await sendCaptureError(DuetErrorCode.modelLoadFailed);
    await stopTimesOut();
  });

  test('a new start forgets the old failure', () async {
    await media.startRecording();
    await sendCaptureError(DuetErrorCode.recordingError);
    await media.startRecording();
    await sendState('recording');
    final pending = media.stopRecordingAndAwaitFile();
    await sendVideoFile('/back.mp4', 'back');
    expect((await pending).filePath, '/back.mp4');
  });

  test('closing the camera forgets it as well', () async {
    await media.startRecording();
    await sendCaptureError(DuetErrorCode.recordingError);
    await media.dispose();
    await stopTimesOut();
  });
}
