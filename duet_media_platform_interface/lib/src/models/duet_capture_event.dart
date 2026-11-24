import 'package:duet_media_platform_interface/src/models/duet_camera_loss_reason.dart';
import 'package:equatable/equatable.dart';

part 'duet_camera_available.dart';
part 'duet_camera_unavailable.dart';

/// Events emitted by the native camera session.
///
/// Listen on `DuetMediaPlatform.captureEventStream` to receive these.
sealed class DuetCaptureEvent extends Equatable {
  const DuetCaptureEvent();

  @override
  List<Object?> get props => const [];
}

/// A video recording has been finalized and the file is ready.
final class VideoFileReady extends DuetCaptureEvent {
  /// Creates a [VideoFileReady].
  const VideoFileReady({
    required this.filePath,
    required this.cameraId,
    this.thumbnailPath,
  });

  /// Absolute path to the video file.
  final String filePath;

  /// The camera that produced this file.
  final String cameraId;

  /// Path of a JPEG poster frame generated from the recording, ready for
  /// gallery tiles — null when generation failed on the platform side.
  final String? thumbnailPath;

  @override
  List<Object?> get props => [filePath, cameraId, thumbnailPath];
}

/// A photo has been captured (manual or auto).
final class PhotoCaptured extends DuetCaptureEvent {
  /// Creates a [PhotoCaptured].
  const PhotoCaptured({required this.filePath, required this.cameraId});

  /// Absolute path to the photo file.
  final String filePath;

  /// The camera that captured this photo.
  final String cameraId;

  @override
  List<Object?> get props => [filePath, cameraId];
}

/// The session state has changed.
final class StateChanged extends DuetCaptureEvent {
  /// Creates a [StateChanged].
  const StateChanged({required this.stateName});

  /// The new state name as a string.
  final String stateName;

  @override
  List<Object?> get props => [stateName];
}

/// A non-error notice from the native session — e.g. thermal degradation
/// engaging ("analysis cadence reduced under thermal pressure") or an iOS
/// system-pressure frame-rate reduction. Informational only: the session
/// keeps running; no action is required.
final class CaptureInfo extends DuetCaptureEvent {
  /// Creates a [CaptureInfo].
  const CaptureInfo({required this.message, this.cameraId});

  /// Human-readable description of what the session adjusted or observed.
  final String message;

  /// The camera concerned, when the notice is camera-specific.
  final String? cameraId;

  @override
  List<Object?> get props => [message, cameraId];
}

/// An error occurred during capture.
final class CaptureError extends DuetCaptureEvent {
  /// Creates a [CaptureError].
  const CaptureError({required this.message, this.code, this.cameraId});

  /// Human-readable error description.
  final String message;

  /// Optional machine-readable error code.
  final String? code;

  /// The camera that experienced the error, if applicable.
  final String? cameraId;

  @override
  List<Object?> get props => [message, code, cameraId];
}
