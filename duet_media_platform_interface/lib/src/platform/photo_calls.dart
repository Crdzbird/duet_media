import 'package:duet_media_platform_interface/src/models/models.dart';

/// The photos of a platform, and the gallery of the device.
abstract interface class PhotoCalls {
  /// Takes a single photo on demand.
  ///
  /// In dual-camera mode, [cameraId] specifies which camera to use.
  /// If omitted in dual mode, captures from the primary (back) camera.
  ///
  /// [jpegQuality] is 1-100 (null = platform default).
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  });

  /// Starts automatic photo capture with the given [config].
  ///
  /// Photos are emitted as [PhotoCaptured] events on
  /// `captureEventStream`. Only one auto-capture session is active
  /// at a time - calling this replaces any prior configuration.
  Future<void> startAutoCapture(DuetPhotoCaptureConfig config);

  /// Stops the current automatic photo capture session.
  Future<void> stopAutoCapture();

  /// Copies a finished capture (photo or video) into the device gallery
  /// and returns the platform's gallery identifier.
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  });
}
