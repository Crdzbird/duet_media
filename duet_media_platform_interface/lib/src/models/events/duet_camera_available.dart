part of '../duet_capture_event.dart';

/// A camera that was lost to another client is free again, so the app
/// can reopen it (`startPreview`, or `reinitialize` after a dispose).
///
/// Sent after a [CameraUnavailable] whose reason is contention: on
/// Android once the camera service reports the camera available (face
/// unlock closed it, for example), on iOS when the session interruption
/// ends. A [CaptureInfo] subtype, so existing handlers keep working.
final class CameraAvailable extends CaptureInfo {
  /// Creates a [CameraAvailable].
  const factory CameraAvailable({
    required String message,
    required String cameraId,
  }) = CameraAvailable._;

  const CameraAvailable._({
    required super.message,
    required String super.cameraId,
  });

  @override
  String get cameraId => super.cameraId ?? '';
}
