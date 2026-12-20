import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart';

/// A device that opens cameras for `DuetCamera` and counts what happens.
final class CameraDevice extends DuetMediaHostApi {
  CameraDevice({this.lenses = ApiLensDirection.values, this.hasDual = false});

  /// Makes every controller of the test use [device].
  static CameraDevice install(CameraDevice device) {
    DuetMediaPlatform.instance = MethodChannelDuetMedia(hostApi: device);
    return device;
  }

  final List<ApiLensDirection> lenses;
  final bool hasDual;
  final List<String> calls = [];

  /// The config of each started analysis.
  final List<ApiFrameAnalysisConfig> analyses = [];

  /// Thrown when a camera is opened, until it is cleared.
  Exception? refusal;

  bool isOpen = false;

  /// Whether the last session was opened with sound.
  bool? audioEnabled;

  @override
  Future<ApiDeviceCapabilities> queryDeviceCapabilities() async =>
      ApiDeviceCapabilities(
        supportsDualCamera: hasDual,
        maxSingleResolution: ApiResolutionPreset.fhd1080,
        cameras: [
          for (final lens in lenses)
            ApiCameraDescription(
              id: lens.name,
              lensDirection: lens,
              sensorOrientation: 90,
            ),
        ],
      );

  @override
  Future<ApiTextureIds> initialize(
    ApiCameraMode mode,
    ApiResolutionConfig? primaryResolution,
    ApiResolutionConfig? secondaryResolution,
    bool? previewEnabled,
    bool? audioEnabled,
  ) async {
    final refusal = this.refusal;
    if (refusal != null) throw refusal;
    isOpen = true;
    this.audioEnabled = audioEnabled;
    final isDual = mode.type == ApiCameraModeType.dual;
    calls.add(isDual ? 'open both' : 'open ${mode.cameraId}');
    return ApiTextureIds(primary: 1, secondary: isDual ? 2 : null);
  }

  @override
  Future<void> startPreview() async => calls.add('startPreview');

  @override
  Future<void> stopPreview() async => calls.add('stopPreview');

  @override
  Future<void> switchCamera(String cameraId) async =>
      calls.add('switch to $cameraId');

  @override
  Future<void> startFrameAnalysis(ApiFrameAnalysisConfig config) async =>
      analyses.add(config);

  @override
  Future<void> stopFrameAnalysis() async => calls.add('stopFrameAnalysis');

  @override
  Future<void> disposeCamera() async {
    isOpen = false;
    calls.add('close');
  }
}

/// The answer of a user who does not allow the camera.
final denied = PlatformException(code: DuetErrorCode.permissionDenied);
