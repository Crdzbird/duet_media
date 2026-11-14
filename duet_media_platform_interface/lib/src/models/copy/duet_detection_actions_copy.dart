import 'package:duet_media_platform_interface/src/models/duet_detection_actions.dart';

/// Copy support for [DuetDetectionActions].
extension DuetDetectionActionsCopy on DuetDetectionActions {
  /// Copies with the given fields replaced.
  ///
  /// The nullable fields take a getter: pass `recordingDuration: () => null`
  /// to clear one, and omit it to keep the current value.
  DuetDetectionActions copyWith({
    bool? takePhoto,
    bool? startRecording,
    bool? startStreaming,
    String? Function()? photoOutputDirectory,
    String? Function()? videoOutputDirectory,
    Duration? Function()? recordingDuration,
    int? Function()? photoJpegQuality,
    Duration? Function()? photoInterval,
    Duration? Function()? maxRecordingDuration,
    int? Function()? videoBitrate,
  }) => DuetDetectionActions(
    takePhoto: takePhoto ?? this.takePhoto,
    startRecording: startRecording ?? this.startRecording,
    startStreaming: startStreaming ?? this.startStreaming,
    photoOutputDirectory: photoOutputDirectory == null
        ? this.photoOutputDirectory
        : photoOutputDirectory(),
    videoOutputDirectory: videoOutputDirectory == null
        ? this.videoOutputDirectory
        : videoOutputDirectory(),
    recordingDuration: recordingDuration == null
        ? this.recordingDuration
        : recordingDuration(),
    photoJpegQuality: photoJpegQuality == null
        ? this.photoJpegQuality
        : photoJpegQuality(),
    photoInterval: photoInterval == null ? this.photoInterval : photoInterval(),
    maxRecordingDuration: maxRecordingDuration == null
        ? this.maxRecordingDuration
        : maxRecordingDuration(),
    videoBitrate: videoBitrate == null ? this.videoBitrate : videoBitrate(),
  );
}
