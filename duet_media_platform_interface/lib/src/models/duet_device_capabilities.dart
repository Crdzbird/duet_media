import 'package:duet_media_platform_interface/src/models/camera_lookup.dart';
import 'package:duet_media_platform_interface/src/models/duet_camera_description.dart';
import 'package:duet_media_platform_interface/src/models/duet_resolution_preset.dart';
import 'package:equatable/equatable.dart';

/// Reports the camera capabilities of the current device.
final class DuetDeviceCapabilities extends Equatable with CameraLookup {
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

  /// Whether object detection with a model can run in this build.
  ///
  /// This depends on the app and not on the device: the runtime comes with the
  /// `duet_media_detection` package. Without it `startFrameAnalysis` with a
  /// model fails with `model_load_failed`, while motion, human and low-light
  /// analysis still work.
  final bool supportsObjectDetection;

  /// How many cameras can run at once, at least 1.
  ///
  /// Read this before offering a mode with several cameras. It does not follow
  /// from the number of [cameras]: a Galaxy Tab Active5 Pro has three and can
  /// run one, while a Pixel 7 Pro has two and can run both.
  final int maxConcurrentCameras;

  /// The camera ids that can run together, one list for each combination.
  ///
  /// Android reports them. The list is empty on Apple platforms and on a device
  /// that can run one camera only. A combination is not a pool to pick from:
  /// `{0, 1}` and `{0, 2}` do not allow `{1, 2}`.
  final List<List<String>> concurrentCameraSets;

  /// Whether more than one camera can run at once, in any combination.
  ///
  /// [supportsDualCamera] is about a front and a back camera, which is the pair
  /// this plugin can open.
  bool get supportsConcurrentCameras => maxConcurrentCameras > 1;

  /// The highest resolution supported for single-camera mode.
  final DuetResolutionPreset maxSingleResolution;

  /// The highest resolution supported per camera in dual mode.
  ///
  /// `null` if dual-camera is not supported.
  final DuetResolutionPreset? maxDualResolution;

  /// All cameras available on the device.
  @override
  final List<DuetCameraDescription> cameras;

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
