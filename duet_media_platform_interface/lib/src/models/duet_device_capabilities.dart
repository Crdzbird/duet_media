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
    this.maxConcurrentCameras = 1,
    this.concurrentCameraSets = const [],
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

  /// How many cameras this device can stream at once.
  ///
  /// At least 1 — every device with a camera can run one. **This is not
  /// derivable from [cameras].length**, and the two can point opposite
  /// ways: a Galaxy Tab Active5 Pro reports three cameras and a limit of
  /// 1, because the platform advertises no concurrent combination at
  /// all, while a Pixel 7 Pro reports two cameras and a limit of 2.
  ///
  /// Read this before offering a multi-camera mode, rather than counting
  /// [cameras] or assuming a device with several lenses can use them
  /// together.
  final int maxConcurrentCameras;

  /// The specific camera combinations that can run together, when the
  /// platform enumerates them.
  ///
  /// Android fills this from `getConcurrentCameraIds()`. Empty on Apple
  /// platforms, which expose no equivalent — there
  /// [maxConcurrentCameras] is the whole answer. Also empty on an
  /// Android device that advertises no concurrent support.
  ///
  /// Each entry is a combination the platform guarantees, not a pool to
  /// pick any N from: a device may allow `{0, 1}` and `{0, 2}` without
  /// allowing `{1, 2}`.
  final List<List<String>> concurrentCameraSets;

  /// Whether more than one camera can stream simultaneously.
  ///
  /// Broader than [supportsDualCamera], which specifically means a
  /// front+back pair — the mode this plugin implements.
  bool get supportsConcurrentCameras => maxConcurrentCameras > 1;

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
  ///
  /// Convenient, and lossy: a device with two front cameras has one of
  /// them returned here and the other reachable only through
  /// [camerasFacing] or [cameras]. Prefer [camerasFacing] when the app
  /// offers the user a choice.
  DuetCameraDescription? cameraFacing(DuetLensDirection direction) {
    for (final camera in cameras) {
      if (camera.lensDirection == direction) return camera;
    }
    return null;
  }

  /// Every camera facing [direction], in the order the platform reported
  /// them.
  ///
  /// [cameraFacing] answers "give me a front camera"; this answers "which
  /// front cameras are there". They differ on real hardware more often
  /// than expected — a Galaxy Tab Active5 Pro exposes **two** front
  /// cameras, and the second is invisible to any app that only ever asks
  /// for [frontCamera].
  ///
  /// Empty when the device has none, so it is safe to iterate directly.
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
    maxConcurrentCameras,
    concurrentCameraSets,
  ];
}
