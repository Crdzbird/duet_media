import 'package:duet_media_platform_interface/src/models/duet_lens_direction.dart';
import 'package:equatable/equatable.dart';

/// Describes a camera available on the device.
final class DuetCameraDescription extends Equatable {
  /// Creates a [DuetCameraDescription].
  const DuetCameraDescription({
    required this.id,
    required this.lensDirection,
    required this.sensorOrientation,
    this.minZoom,
    this.maxZoom,
  });

  /// Opaque platform-specific camera identifier.
  final String id;

  /// The direction the camera lens faces.
  final DuetLensDirection lensDirection;

  /// Clockwise angle through which the output image needs to be rotated
  /// to be upright on the device screen in its native orientation.
  final int sensorOrientation;

  /// Minimum zoom ratio the camera supports (< 1.0 on devices that expose
  /// an ultra-wide through the same logical camera). Null when the
  /// platform did not report a range.
  final double? minZoom;

  /// Maximum zoom ratio the camera supports. Null when the platform did
  /// not report a range. Use it to clamp pinch-to-zoom UIs instead of
  /// discovering the limit through silent native clamping.
  final double? maxZoom;

  @override
  List<Object?> get props =>
      [id, lensDirection, sensorOrientation, minZoom, maxZoom];
}
