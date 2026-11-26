import 'package:duet_media/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show ApiCaptureEvent;

import 'native_events.dart';

/// Delivers a typed camera loss for [cameraId], as the native sessions
/// send it: the established error code plus the [reason] wire name.
Future<void> sendCameraLost(String reason, String cameraId) => sendNativeEvent(
  'onCaptureEvent',
  ApiCaptureEvent(
    type: 'error',
    code: reason == 'disconnected'
        ? DuetErrorCode.cameraDisconnected
        : DuetErrorCode.cameraError,
    message: 'Camera $cameraId $reason',
    cameraId: cameraId,
    reason: reason,
  ),
);

/// Delivers the notice that [cameraId] is free again.
Future<void> sendCameraAvailable(String cameraId) => sendNativeEvent(
  'onCaptureEvent',
  ApiCaptureEvent(
    type: 'cameraAvailable',
    cameraId: cameraId,
    message: 'Camera $cameraId is available again',
  ),
);
