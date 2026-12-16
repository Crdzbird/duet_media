part of 'duet_camera_mode.dart';

/// Standard single-camera capture mode.
final class SingleCameraMode extends DuetCameraMode {
  /// Creates a [SingleCameraMode] targeting the camera with [cameraId].
  const SingleCameraMode({required this.cameraId});

  /// The platform-specific camera identifier.
  final String cameraId;

  @override
  List<Object?> get props => [cameraId];
}
