import 'package:duet_media/src/media/media_controls.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Public API for the duet_media plugin.
///
/// Provides single-camera (default) and dual-camera (opt-in) video
/// capture with photo capture support during recording.
///
/// ```dart
/// final media = DuetMedia();
/// final caps = await media.queryDeviceCapabilities();
/// final cameras = caps.cameras;
/// final back = cameras.firstWhere(
///   (c) => c.lensDirection == DuetLensDirection.back,
/// );
///
/// final textures = await media.initialize(
///   mode: SingleCameraMode(cameraId: back.id),
/// );
/// await media.startPreview();
/// // Use Texture(textureId: textures.primary) in your widget tree
/// ```
class DuetMedia extends MediaControls {
  /// Creates a [DuetMedia] instance.
  ///
  /// Optionally inject a [platform] for testing.
  DuetMedia({DuetMediaPlatform? platform})
    : platform = platform ?? DuetMediaPlatform.instance;

  @override
  final DuetMediaPlatform platform;
}
