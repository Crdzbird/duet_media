import 'package:duet_media/src/controller/controller_switch.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Takes photos, and saves captures to the gallery.
abstract class ControllerPhotos extends ControllerSwitch {
  /// Captures a still photo; also recorded in
  /// `DuetCameraValue.lastPhotoPath`.
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) async {
    final path = await media.takePicture(
      cameraId: cameraId,
      jpegQuality: jpegQuality,
      flash: flash,
    );
    update((v) => v.copyWith(lastPhotoPath: path));
    return path;
  }

  /// Starts automatic photo capture; see `DuetMedia.startAutoCapture`.
  Future<void> startAutoCapture(DuetPhotoCaptureConfig config) =>
      media.startAutoCapture(config);

  /// Stops automatic photo capture.
  Future<void> stopAutoCapture() => media.stopAutoCapture();

  /// Saves a finished capture to the device gallery; see
  /// `DuetMedia.saveToGallery`.
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  }) => media.saveToGallery(
    filePath,
    album: album,
    latitude: latitude,
    longitude: longitude,
  );
}
