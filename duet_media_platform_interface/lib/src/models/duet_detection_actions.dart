import 'package:equatable/equatable.dart';

/// Actions to auto-trigger when the object detector fires (debounced).
///
/// Any combination may be enabled - e.g. capture a photo *and* stream
/// frames on every detection event. Each action targets the camera whose
/// analyzer detected, so in dual mode with both cameras analyzing, a front
/// detection photographs/records/streams the front camera.
///
/// The default (`const DuetDetectionActions()`) triggers nothing: detections
/// are still reported on the analysis stream.
final class DuetDetectionActions extends Equatable {
  /// Creates a [DuetDetectionActions].
  const DuetDetectionActions({
    this.takePhoto = false,
    this.startRecording = false,
    this.startStreaming = false,
    this.photoOutputDirectory,
    this.videoOutputDirectory,
    this.recordingDuration,
    this.photoJpegQuality,
    this.photoInterval,
    this.maxRecordingDuration,
    this.videoBitrate,
  }) : assert(
         photoJpegQuality == null ||
             (photoJpegQuality >= 1 && photoJpegQuality <= 100),
         'photoJpegQuality must be 1 to 100',
       ),
       assert(
         videoBitrate == null || videoBitrate > 0,
         'videoBitrate must be positive',
       );

  /// Capture a still photo on detection.
  final bool takePhoto;

  /// Start video recording on detection (no-op while already recording).
  final bool startRecording;

  /// Stream JPEG frames from the detecting camera to
  /// `DuetMediaPlatform.streamFrameStream` while detections keep firing
  /// (window controlled by `DuetStreamConfig.duration`).
  final bool startStreaming;

  /// Directory for auto-captured photos. Null uses the platform cache.
  final String? photoOutputDirectory;

  /// Directory for auto-recorded videos. Null uses the platform cache.
  final String? videoOutputDirectory;

  /// Auto-stop window for detection-triggered recording; each new detection
  /// extends it. Null records until `stopRecording()` is called.
  final Duration? recordingDuration;

  /// JPEG quality 1-100 for auto-captured photos. Null uses the platform
  /// default.
  final int? photoJpegQuality;

  /// Minimum interval between auto-captured photos. Null falls back to the
  /// event debounce - at most one photo per detection event.
  final Duration? photoInterval;

  /// Hard cap on a detection-triggered recording's total length. Unlike
  /// [recordingDuration] (a sliding window that re-detections extend),
  /// extensions can never push past this. Null means uncapped.
  final Duration? maxRecordingDuration;

  /// Video encoding bitrate in bits/second for detection-triggered
  /// recordings. Null uses the platform default.
  final int? videoBitrate;

  /// Whether any action is enabled.
  bool get isActive => takePhoto || startRecording || startStreaming;

  @override
  List<Object?> get props => [
    takePhoto,
    startRecording,
    startStreaming,
    photoOutputDirectory,
    videoOutputDirectory,
    recordingDuration,
    photoJpegQuality,
    photoInterval,
    maxRecordingDuration,
    videoBitrate,
  ];
}
