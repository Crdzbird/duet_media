import 'package:duet_media/src/media/media_session.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Takes photos, and saves captures to the gallery.
abstract class MediaPhotos extends MediaSession {
  /// Takes a single photo on demand.
  ///
  /// Returns the absolute file path of the captured photo.
  /// In dual mode, [cameraId] selects which camera to use.
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) => platform.takePicture(
    cameraId: cameraId,
    jpegQuality: jpegQuality,
    flash: flash,
  );

  /// Starts automatic photo capture with the given [config].
  ///
  /// Photos are emitted as [PhotoCaptured] events.
  Future<void> startAutoCapture(DuetPhotoCaptureConfig config) =>
      platform.startAutoCapture(config);

  /// Stops automatic photo capture.
  Future<void> stopAutoCapture() => platform.stopAutoCapture();

  /// Copies a finished capture (photo or video) into the device gallery
  /// and returns the gallery identifier (Android content URI / iOS
  /// PHAsset localIdentifier). The source file is left in place.
  ///
  /// Android inserts via scoped MediaStore into `Pictures/<album>` or
  /// `Movies/<album>` (no permission needed on API 29+). iOS adds to the
  /// photo library - declare `NSPhotoLibraryAddUsageDescription`.
  /// [latitude]/[longitude] write GPS EXIF into photos (Android) and
  /// attach a PhotoKit location to photos and videos (iOS); pass them
  /// from your own location source - the plugin never touches location
  /// permissions. Not supported on macOS.
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  }) => platform.saveToGallery(
    filePath,
    album: album,
    latitude: latitude,
    longitude: longitude,
  );
}
