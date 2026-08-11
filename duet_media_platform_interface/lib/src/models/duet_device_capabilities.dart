import 'package:duet_media_platform_interface/src/models/duet_camera_description.dart';
import 'package:duet_media_platform_interface/src/models/duet_lens_direction.dart';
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
    this.supportsObjectDetection = false,
  });

  /// Whether the device supports simultaneous dual-camera capture.
  final bool supportsDualCamera;

  /// Whether model-backed object detection can run in this build.
  ///
  /// Unlike every other field here this is a property of the BUILD, not the
  /// hardware. An app opts the TensorFlow Lite runtime in by depending on
  /// `duet_media_detection`; without it the runtime is not shipped (worth
  /// about 4.4 MB of native payload per ABI) and this reports false.
  ///
  /// When false, `startFrameAnalysis(modelPath: ...)` fails with
  /// `model_load_failed` — read this instead of inferring the state from
  /// that failure. Motion, human and low-light analysis are unaffected and
  /// keep working either way, so a UI should hide model-backed features
  /// rather than the whole analysis surface.
  ///
  /// Always false on macOS, which has never shipped the runtime.
  final bool supportsObjectDetection;

  /// The highest resolution supported for single-camera mode.
  final DuetResolutionPreset maxSingleResolution;

  /// The highest resolution supported per camera in dual mode.
  ///
  /// `null` if dual-camera is not supported.
  final DuetResolutionPreset? maxDualResolution;

  /// All cameras available on the device.
  final List<DuetCameraDescription> cameras;

  /// The back camera, or null if the device has none.
  ///
  /// Saves the `cameras.firstWhere(...)` every caller otherwise writes;
  /// prefer this over indexing [cameras], whose order is not guaranteed.
  DuetCameraDescription? get backCamera => cameraFacing(DuetLensDirection.back);

  /// The front camera, or null if the device has none.
  DuetCameraDescription? get frontCamera =>
      cameraFacing(DuetLensDirection.front);

  /// The first camera facing [direction], or null if there is none.
  DuetCameraDescription? cameraFacing(DuetLensDirection direction) {
    for (final camera in cameras) {
      if (camera.lensDirection == direction) return camera;
    }
    return null;
  }

  /// The camera with [id], or null when the device does not report it.
  DuetCameraDescription? cameraById(String id) {
    for (final camera in cameras) {
      if (camera.id == id) return camera;
    }
    return null;
  }

  /// Whether a front-facing camera exists — the check to make before
  /// offering a flip control or a selfie mode.
  bool get hasFrontCamera => frontCamera != null;

  @override
  List<Object?> get props => [
    supportsDualCamera,
    maxSingleResolution,
    maxDualResolution,
    cameras,
    supportsObjectDetection,
  ];
}
