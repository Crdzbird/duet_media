part of 'duet_camera_mode.dart';

/// Simultaneous front + back camera capture mode.
///
/// Requires device support - check
/// `DuetDeviceCapabilities.supportsDualCamera` before using.
final class DualCameraMode extends DuetCameraMode {
  /// Creates a [DualCameraMode] with explicit camera IDs.
  const DualCameraMode({
    required this.frontCameraId,
    required this.backCameraId,
  });

  /// The platform-specific front camera identifier.
  final String frontCameraId;

  /// The platform-specific back camera identifier.
  final String backCameraId;

  @override
  List<Object?> get props => [frontCameraId, backCameraId];
}
