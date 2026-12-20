import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// A host API for a device with a back camera "0" (zoom 0.5 to 5) and a
/// front camera "1", recording the name of every command it receives.
final class TwoCameraHostApi extends DuetMediaHostApi {
  /// Command names, in call order.
  final List<String> calls = [];

  @override
  Future<ApiDeviceCapabilities> queryDeviceCapabilities() async =>
      ApiDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: ApiResolutionPreset.values.first,
        cameras: [
          ApiCameraDescription(
            id: '0',
            lensDirection: ApiLensDirection.back,
            sensorOrientation: 90,
            minZoom: 0.5,
            maxZoom: 5,
          ),
          ApiCameraDescription(
            id: '1',
            lensDirection: ApiLensDirection.front,
            sensorOrientation: 270,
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
  ) async => ApiTextureIds(primary: 1);

  @override
  Future<void> startPreview() async => calls.add('startPreview');

  @override
  Future<void> stopPreview() async => calls.add('stopPreview');

  @override
  Future<void> disposeCamera() async {}

  @override
  Future<void> switchCamera(String cameraId) async =>
      calls.add('switchCamera $cameraId');

  @override
  Future<void> startRecording(
    String? outputDirectory,
    int? videoBitrate,
    int? maxDurationMs,
    bool? audioEnabled,
    String? videoCodec,
    String? engine,
    double? timelapseSpeed,
    ApiCompositeConfig? composite,
    ApiBackgroundRecordingConfig? background,
  ) async => calls.add('startRecording');

  @override
  Future<void> stopRecording() async => calls.add('stopRecording');
}
