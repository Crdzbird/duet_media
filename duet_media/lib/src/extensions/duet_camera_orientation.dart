import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetCameraDescription, DuetLensDirection;

/// How to show a camera's texture upright.
extension DuetCameraOrientation on DuetCameraDescription {
  /// Whether this is a front (user-facing) camera, which is
  /// conventionally shown mirrored.
  bool get isFrontFacing => lensDirection == DuetLensDirection.front;

  /// Clockwise degrees to rotate this camera's texture so it is upright
  /// when the display is rotated by [displayRotationDegrees] (the value
  /// `deviceRotationStream` reports).
  ///
  /// This is the plugin's documented rule on every platform: a back
  /// camera turns against the display rotation, a front camera with it.
  int uprightRotation(int displayRotationDegrees) => isFrontFacing
      ? (sensorOrientation + displayRotationDegrees) % 360
      : (sensorOrientation - displayRotationDegrees + 360) % 360;
}
