import 'package:duet_media_platform_interface/src/channel/channel_platform.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/photo_capture_config.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// The photo calls over the platform channel.
mixin ChannelPhotos on ChannelPlatform {
  @override
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) => send(() => hostApi.takePicture(cameraId, jpegQuality, flash.name));

  @override
  Future<void> startAutoCapture(DuetPhotoCaptureConfig config) =>
      send(() => hostApi.startAutoCapture(config.toApi()));

  @override
  Future<void> stopAutoCapture() => send(() => hostApi.stopAutoCapture());

  @override
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  }) => send(() => hostApi.saveToGallery(filePath, album, latitude, longitude));
}
