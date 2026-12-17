import 'dart:async';

import 'package:duet_media/src/media/media_recording.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart' show PlatformException;

/// Records, and waits for the finished files.
abstract class MediaFinishedFiles extends MediaRecording {
  /// Stops recording and completes with the finished file.
  ///
  /// [stopRecording] returns as soon as the platform accepts the stop;
  /// the file itself arrives later on [captureEventStream], because
  /// finalizing a container takes time. This waits for that event, which
  /// is what callers who want the path almost always need:
  ///
  /// ```dart
  /// final video = await media.stopRecordingAndAwaitFile();
  /// await media.saveToGallery(video.filePath);
  /// ```
  ///
  /// The listener is attached before the stop is sent, because the event
  /// can land before the stop call returns.
  ///
  /// Throws the same as [stopRecordingAndAwaitFiles]. A dual-camera recording
  /// that is not composited produces one file per camera; this returns
  /// whichever finishes first, so use [stopRecordingAndAwaitFiles] there.
  Future<VideoFileReady> stopRecordingAndAwaitFile({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final files = await stopRecordingAndAwaitFiles(count: 1, timeout: timeout);
    return files.first;
  }

  /// Stops recording and completes with the first [count] finished files,
  /// in arrival order.
  ///
  /// Pass `count: 2` for a dual-camera recording that is not composited,
  /// which finalizes one file per camera:
  ///
  /// ```dart
  /// final files = await media.stopRecordingAndAwaitFiles(count: 2);
  /// final back = files.firstWhere((f) => f.cameraId == backCameraId);
  /// ```
  ///
  /// Throws [TimeoutException] when fewer than [count] files arrive within
  /// [timeout], a [PlatformException] as soon as the platform reports that a
  /// file is missing, and whatever [stopRecording] throws.
  Future<List<VideoFileReady>> stopRecordingAndAwaitFiles({
    required int count,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final files = <VideoFileReady>[];
    final arrived = Completer<void>();
    arrived.future.ignore();
    void onEvent(DuetCaptureEvent event) {
      if (arrived.isCompleted) return;
      if (event is VideoFileReady) files.add(event);
      if (files.length >= count) return arrived.complete();
      if (event is! CaptureError) return;
      if (event.code != DuetErrorCode.recordingFailed) return;
      arrived.completeError(
        PlatformException(code: event.code!, message: event.message),
      );
    }

    final subscription = captureEventStream.listen(onEvent);
    try {
      await stopRecording();
      await arrived.future.timeout(timeout);
      return files.sublist(0, count);
    } finally {
      await subscription.cancel();
    }
  }

  /// Records for [duration], then stops and returns the finished file.
  ///
  /// Convenience for fixed-length clips; see [startRecording] for the
  /// parameters.
  Future<VideoFileReady> recordFor(
    Duration duration, {
    String? outputDirectory,
    int? videoBitrate,
    bool audioEnabled = true,
    DuetVideoCodec codec = DuetVideoCodec.h264,
    Duration fileTimeout = const Duration(seconds: 10),
  }) async {
    await startRecording(
      outputDirectory: outputDirectory,
      videoBitrate: videoBitrate,
      audioEnabled: audioEnabled,
      codec: codec,
    );
    await Future<void>.delayed(duration);
    return await stopRecordingAndAwaitFile(timeout: fileTimeout);
  }
}
