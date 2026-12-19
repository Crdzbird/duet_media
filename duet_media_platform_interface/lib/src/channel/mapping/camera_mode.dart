import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes a camera mode for the host.
extension CameraModeToApi on DuetCameraMode {
  /// This value as the host takes it.
  ApiCameraMode toApi() => switch (this) {
    SingleCameraMode(:final cameraId) => ApiCameraMode(
      type: ApiCameraModeType.single,
      cameraId: cameraId,
    ),
    DualCameraMode(:final frontCameraId, :final backCameraId) => ApiCameraMode(
      type: ApiCameraModeType.dual,
      frontCameraId: frontCameraId,
      backCameraId: backCameraId,
    ),
  };
}
