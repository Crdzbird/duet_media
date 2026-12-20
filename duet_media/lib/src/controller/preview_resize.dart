import 'package:duet_media/src/controller/duet_camera_value.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Keeps the size of the textures up to date.
extension PreviewResize on DuetCameraValue {
  /// The textures after [event], which may carry a new preview size.
  ///
  /// The active camera of a dual session is the back one, which has the primary
  /// texture. A single session has only that one.
  DuetTextureIds? texturesAfter(CaptureInfo event) {
    final size = event.previewSize;
    if (size == null) return textureIds;
    if (isDualSession && event.cameraId != activeCameraId) {
      return textureIds?.copyWith(
        secondaryWidth: size.width,
        secondaryHeight: size.height,
      );
    }
    return textureIds?.copyWith(
      primaryWidth: size.width,
      primaryHeight: size.height,
    );
  }
}
