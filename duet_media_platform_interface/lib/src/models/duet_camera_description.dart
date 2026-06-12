import 'package:duet_media_platform_interface/src/models/duet_lens_direction.dart';
import 'package:equatable/equatable.dart';

/// Describes a camera available on the device.
final class DuetCameraDescription extends Equatable {
  /// Creates a [DuetCameraDescription].
  const DuetCameraDescription({
    required this.id,
    required this.lensDirection,
    required this.sensorOrientation,
  });

  /// Opaque platform-specific camera identifier.
  final String id;

  /// The direction the camera lens faces.
  final DuetLensDirection lensDirection;

  /// Clockwise angle through which the output image needs to be rotated
  /// to be upright on the device screen in its native orientation.
  final int sensorOrientation;

  @override
  List<Object?> get props => [id, lensDirection, sensorOrientation];
}
