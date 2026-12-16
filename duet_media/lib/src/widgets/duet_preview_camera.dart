import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetTextureIds;

/// Which camera of a [DuetTextureIds] pair a `DuetCameraPreview` renders.
enum DuetPreviewCamera {
  /// The primary camera (the only camera in single mode).
  primary,

  /// The secondary camera of a dual session.
  secondary,
}
