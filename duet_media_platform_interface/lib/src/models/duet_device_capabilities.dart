import 'package:duet_media_platform_interface/src/models/duet_camera_description.dart';
import 'package:duet_media_platform_interface/src/models/duet_resolution_preset.dart';
import 'package:equatable/equatable.dart';

/// Reports the camera capabilities of the current device.
final class DuetDeviceCapabilities extends Equatable {
  /// Creates a [DuetDeviceCapabilities].
  const DuetDeviceCapabilities({
    required this.supportsDualCamera,
    required this.maxSingleResolution,
    required this.cameras,
    this.maxDualResolution,
  });

  /// Whether the device supports simultaneous dual-camera capture.
  final bool supportsDualCamera;

  /// The highest resolution supported for single-camera mode.
  final DuetResolutionPreset maxSingleResolution;

  /// The highest resolution supported per camera in dual mode.
  ///
  /// `null` if dual-camera is not supported.
  final DuetResolutionPreset? maxDualResolution;

  /// All cameras available on the device.
  final List<DuetCameraDescription> cameras;

  @override
  List<Object?> get props => [
    supportsDualCamera,
    maxSingleResolution,
    maxDualResolution,
    cameras,
  ];
}
