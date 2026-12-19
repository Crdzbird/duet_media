part of '../duet_capture_event.dart';

/// A camera was lost or refused: evicted by another client, refused by
/// policy, interrupted, or failed.
///
/// A [CaptureError] subtype, so code matching on [CaptureError] and its
/// `code` (`camera_disconnected`, `camera_error`, `camera_interrupted`)
/// keeps working; match on this type to read the typed [reason]. On
/// Android the session falls back to `initialized` after this event;
/// reopen with `startPreview`, after `CameraAvailable` when
/// [DuetCameraLossReason.isContention] is true.
final class CameraUnavailable extends CaptureError {
  /// Creates a [CameraUnavailable].
  const factory CameraUnavailable({
    required String message,
    required DuetCameraLossReason reason,
    String? code,
    String? cameraId,
  }) = CameraUnavailable._;

  const CameraUnavailable._({
    required super.message,
    required this.reason,
    super.code,
    super.cameraId,
  });

  /// Why the camera was lost or refused.
  final DuetCameraLossReason reason;

  @override
  List<Object?> get props => [message, code, cameraId, reason];
}
