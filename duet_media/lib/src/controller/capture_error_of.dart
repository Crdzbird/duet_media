import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart' show PlatformException;

/// What a failed call means for `DuetCameraValue.lastError`.
CaptureError captureErrorOf(Exception error) => switch (error) {
  PlatformException(:final code, :final message) => CaptureError(
    message: message ?? code,
    code: code,
  ),
  _ => CaptureError(message: '$error'),
};
