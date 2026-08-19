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
    this.minExposureOffset,
    this.maxExposureOffset,
    this.exposureOffsetStep,
    this.hasFlash,
    this.maxFps,
    this.maxHighSpeedFps,
    this.physicalCameraIds = const [],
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

  /// Minimum exposure-compensation offset in EV stops (typically
  /// negative). Null when the camera does not support compensation.
  final double? minExposureOffset;

  /// Maximum exposure-compensation offset in EV stops. Null when the
  /// camera does not support compensation.
  final double? maxExposureOffset;

  /// Smallest EV increment applied by `setExposureOffset` (Android;
  /// values are quantized to it). Null on platforms with continuous
  /// bias (iOS) or when unsupported.
  final double? exposureOffsetStep;

  /// Whether the camera has a flash unit (one-shot photo flash + torch).
  final bool? hasFlash;

  /// Highest frame rate this camera sustains in a normal capture session
  /// — the ceiling for `DuetResolutionConfig.fps`. Requesting more is not
  /// an error: the platform simply keeps the rate it can deliver, so read
  /// this before offering a 60 fps option. Null when the platform did not
  /// report frame-rate ranges.
  final int? maxFps;

  /// Highest frame rate this camera reaches through the platform's
  /// dedicated high-speed (slow-motion) capture path. Null when it has
  /// none.
  ///
  /// Recording at these rates is NOT supported by this plugin — they
  /// require a separate capture session type that cannot run the
  /// analysis stream. The value is reported so an app can tell "this
  /// device cannot do 240 fps" apart from "this plugin stops at
  /// [maxFps]".
  final int? maxHighSpeedFps;

  /// The physical sensors behind this camera when it is a logical
  /// multi-camera (Android).
  ///
  /// This is usually why a phone with four visible lenses reports two
  /// cameras: a Pixel 7 Pro hides five back sensors behind logical id
  /// `0` and two front sensors behind `1`. A Galaxy Tab Active5 Pro
  /// hides none — its three cameras are three independent sensors.
  ///
  /// **These ids are not usable as a `cameraId`** anywhere in this
  /// plugin; reaching an individual physical sensor needs a capture
  /// topology this plugin does not implement. They are reported so an
  /// app can tell "one back camera" from "five back sensors presented as
  /// one", which is otherwise indistinguishable.
  ///
  /// Empty when the camera is not a logical multi-camera, and always
  /// empty on Apple platforms, where every lens is already its own
  /// camera.
  final List<String> physicalCameraIds;

  @override
  List<Object?> get props => [
    id,
    lensDirection,
    sensorOrientation,
    minZoom,
    maxZoom,
    minExposureOffset,
    maxExposureOffset,
    exposureOffsetStep,
    hasFlash,
    maxFps,
    maxHighSpeedFps,
    physicalCameraIds,
  ];
}
