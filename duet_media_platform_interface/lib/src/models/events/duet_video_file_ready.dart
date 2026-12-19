part of '../duet_capture_event.dart';

/// A video recording has been finalized and the file is ready.
final class VideoFileReady extends DuetCaptureEvent {
  /// Creates a [VideoFileReady].
  const VideoFileReady({
    required this.filePath,
    required this.cameraId,
    this.thumbnailPath,
    this.hasAudio = false,
  });

  /// Absolute path to the video file.
  final String filePath;

  /// The camera that produced this file.
  final String cameraId;

  /// Path of a JPEG poster frame generated from the recording, ready for
  /// gallery tiles. Null when generation failed on the platform side.
  final String? thumbnailPath;

  /// Whether the file holds the microphone sound: true when it has an
  /// audio track with recorded samples, read from the finished file.
  ///
  /// Every recording carries the sound, in dual camera mode in both files,
  /// unless it was started with `audioEnabled: false` or as a timelapse
  /// (sped-up sound is noise). False also when the microphone delivered
  /// nothing, for example because the device has none.
  final bool hasAudio;

  @override
  List<Object?> get props => [filePath, cameraId, thumbnailPath, hasAudio];
}
