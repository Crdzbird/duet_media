import 'package:duet_media/duet_media.dart';

/// Which cameras the running session can analyze or stream.
extension CameraTargets on DuetCameraValue {
  /// Whether the session runs two cameras.
  bool get isDualSession => textureIds?.isDualCamera ?? false;

  /// Whether [target] can give results in this session.
  ///
  /// A single session runs one camera. Analysis aimed at the other lens
  /// gives no results and no error, and streaming it is refused with
  /// `stream_camera_unavailable`, so the app disables that choice.
  /// [DuetDetectionCamera.both] is always accepted, and means the one
  /// running camera in a single session.
  bool canTarget(DuetDetectionCamera target) {
    final lens = activeCamera?.lensDirection;
    if (isDualSession || lens == null) return true;
    return switch (target) {
      DuetDetectionCamera.back => lens == DuetLensDirection.back,
      DuetDetectionCamera.front => lens == DuetLensDirection.front,
      DuetDetectionCamera.both => true,
    };
  }
}
