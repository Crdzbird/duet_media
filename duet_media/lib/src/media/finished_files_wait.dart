import 'dart:async';

import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart' show PlatformException;

/// Waits for the files of one recording, or for the reason there are none.
final class FinishedFilesWait {
  /// Waits for [count] files. [startFailure] tells why the recording never
  /// started, or gives null.
  FinishedFilesWait({required this.count, required this.startFailure}) {
    _arrived.future.ignore();
  }

  /// How many files complete the wait.
  final int count;

  /// Tells why the recording never started.
  final CaptureError? Function() startFailure;

  final _files = <VideoFileReady>[];
  final _arrived = Completer<List<VideoFileReady>>();

  /// The files in the order they arrive.
  Future<List<VideoFileReady>> get files => _arrived.future;

  /// Takes the next event of the session.
  void onEvent(DuetCaptureEvent event) {
    if (_arrived.isCompleted) return;
    if (event is VideoFileReady) _files.add(event);
    if (_files.length >= count) return _arrived.complete(_files);
    if (event is! CaptureError) return;
    if (event.code == DuetErrorCode.recordingFailed) return _fail(event);
    failIfNeverStarted();
  }

  /// Ends the wait when there is no recording to wait for.
  void failIfNeverStarted() {
    final reason = startFailure();
    if (reason != null && !_arrived.isCompleted) _fail(reason);
  }

  void _fail(CaptureError reason) => _arrived.completeError(
    PlatformException(
      code: reason.code ?? DuetErrorCode.recordingFailed,
      message: reason.message,
    ),
  );
}
