import 'package:duet_media_platform_interface/src/models/duet_camera_description.dart';
import 'package:duet_media_platform_interface/src/models/duet_lens_direction.dart';

/// Finds a camera among the cameras of a device.
mixin CameraLookup {
  /// All cameras of the device.
  List<DuetCameraDescription> get cameras;

  /// The back camera, or null if the device has none.
  ///
  /// Prefer this to an index into [cameras], whose order is not fixed.
  DuetCameraDescription? get backCamera => cameraFacing(DuetLensDirection.back);

  /// The front camera, or null if the device has none.
  DuetCameraDescription? get frontCamera =>
      cameraFacing(DuetLensDirection.front);

  /// The first camera facing [direction], or null if there is none.
  ///
  /// A device can have two cameras on one side. Use [camerasFacing] to let the
  /// user choose between them.
  DuetCameraDescription? cameraFacing(DuetLensDirection direction) {
    for (final camera in cameras) {
      if (camera.lensDirection == direction) return camera;
    }
    return null;
  }

  /// Every camera facing [direction], in the order of the platform.
  ///
  /// Empty when the device has none.
  List<DuetCameraDescription> camerasFacing(DuetLensDirection direction) => [
    for (final camera in cameras)
      if (camera.lensDirection == direction) camera,
  ];

  /// The camera with [id], or null when the device does not report it.
  DuetCameraDescription? cameraById(String id) {
    for (final camera in cameras) {
      if (camera.id == id) return camera;
    }
    return null;
  }

  /// Whether there is a front camera, for a flip button or a selfie mode.
  bool get hasFrontCamera => frontCamera != null;
}
