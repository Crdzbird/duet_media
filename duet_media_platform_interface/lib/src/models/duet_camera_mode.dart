import 'package:equatable/equatable.dart';

/// The camera mode configuration.
///
/// Use [SingleCameraMode] for standard single-camera capture (default).
/// Use [DualCameraMode] for simultaneous front + back capture (opt-in).
sealed class DuetCameraMode extends Equatable {
  const DuetCameraMode();

  @override
  List<Object?> get props => const [];
}

/// Standard single-camera capture mode.
final class SingleCameraMode extends DuetCameraMode {
  /// Creates a [SingleCameraMode] targeting the camera with [cameraId].
  const SingleCameraMode({required this.cameraId});

  /// The platform-specific camera identifier.
  final String cameraId;

  @override
  List<Object?> get props => [cameraId];
}

/// Simultaneous front + back camera capture mode.
///
/// Requires device support — check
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
