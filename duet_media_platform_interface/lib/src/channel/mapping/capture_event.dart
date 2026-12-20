import 'package:duet_media_platform_interface/src/channel/mapping/preview_size.dart';
import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';
import 'package:flutter/foundation.dart' show debugPrint;

/// Reads an event of the session.
extension CaptureEventToModel on ApiCaptureEvent {
  /// Maps a native event to its model, or null when the event type is
  /// unknown (logged and dropped - a newer native may emit event types an
  /// older Dart layer has no use for, and surfacing them as errors would
  /// be noise). Events of a known type that arrive without their required
  /// fields map to a [CaptureError] with [DuetErrorCode.malformedEvent]
  /// instead of throwing inside the platform-channel handler.
  DuetCaptureEvent? toModel() {
    CaptureError malformed() => CaptureError(
      message:
          'Malformed $type event from native '
          '(filePath: $filePath, cameraId: $cameraId, '
          'stateName: $stateName)',
      code: DuetErrorCode.malformedEvent,
      cameraId: cameraId,
    );
    switch (type) {
      case 'videoFileReady':
        final filePath = this.filePath;
        final cameraId = this.cameraId;
        if (filePath == null || cameraId == null) return malformed();
        return VideoFileReady(
          filePath: filePath,
          cameraId: cameraId,
          thumbnailPath: thumbnailPath,
          hasAudio: hasAudio ?? false,
        );
      case 'photoCaptured':
        final filePath = this.filePath;
        final cameraId = this.cameraId;
        if (filePath == null || cameraId == null) return malformed();
        return PhotoCaptured(filePath: filePath, cameraId: cameraId);
      case 'stateChanged':
        final stateName = this.stateName;
        if (stateName == null) return malformed();
        return StateChanged(stateName: stateName);
      case 'info':
        final message = this.message;
        if (message == null) return malformed();
        return CaptureInfo(message: message, cameraId: cameraId);
      case 'previewSize':
        return toPreviewSize() ?? malformed();
      case 'cameraAvailable':
        final cameraId = this.cameraId;
        if (cameraId == null) return malformed();
        return CameraAvailable(
          message: message ?? 'Camera $cameraId is available again',
          cameraId: cameraId,
        );
      case 'error':
        final reason = this.reason;
        if (reason != null) {
          return CameraUnavailable(
            message: message ?? 'Camera unavailable',
            reason: DuetCameraLossReason.fromWire(reason),
            code: code,
            cameraId: cameraId,
          );
        }
        return CaptureError(
          message: message ?? 'Unknown error',
          code: code,
          cameraId: cameraId,
        );
      default:
        debugPrint('duet_media: dropping unknown capture event "$type"');
        return null;
    }
  }
}
