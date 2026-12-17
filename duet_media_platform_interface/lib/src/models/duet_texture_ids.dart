import 'package:equatable/equatable.dart';

/// Holds the Flutter texture IDs, orientation, and resolution info
/// returned after initialization.
///
/// In single-camera mode, only [primary] is set.
/// In dual-camera mode, both [primary] and [secondary] are set.
final class DuetTextureIds extends Equatable {
  /// Creates a [DuetTextureIds].
  const DuetTextureIds({
    required this.primary,
    this.secondary,
    this.primaryOrientation = 0,
    this.secondaryOrientation = 0,
    this.primaryWidth = 1920,
    this.primaryHeight = 1080,
    this.secondaryWidth = 1920,
    this.secondaryHeight = 1080,
    this.texturesAreUpright = false,
  });

  /// Texture ID for the primary camera (or the only camera in single mode).
  final int primary;

  /// Texture ID for the secondary camera in dual mode.
  ///
  /// `null` in single-camera mode.
  final int? secondary;

  /// Clockwise rotation in degrees to apply to the primary texture
  /// for correct display orientation (0, 90, 180, 270).
  final int primaryOrientation;

  /// Clockwise rotation in degrees for the secondary texture.
  final int secondaryOrientation;

  /// Resolution width of the primary camera stream in pixels.
  final int primaryWidth;

  /// Resolution height of the primary camera stream in pixels.
  final int primaryHeight;

  /// Resolution width of the secondary camera stream in pixels.
  final int secondaryWidth;

  /// Resolution height of the secondary camera stream in pixels.
  final int secondaryHeight;

  /// Whether Flutter already rotates and mirrors the textures as the camera
  /// asks, which it does on Android 9 and older.
  ///
  /// `DuetCameraPreview` takes care of it. An app that shows a `Texture` itself
  /// must not rotate it by the sensor orientation again.
  final bool texturesAreUpright;

  /// Whether this represents a dual-camera session.
  bool get isDualCamera => secondary != null;

  /// The display aspect ratio of the primary camera, accounting for
  /// sensor orientation (90/270 degree rotations swap width/height).
  double get primaryAspectRatio {
    final swapped = primaryOrientation == 90 || primaryOrientation == 270;
    final w = swapped ? primaryHeight : primaryWidth;
    final h = swapped ? primaryWidth : primaryHeight;
    return h > 0 ? w / h : 16 / 9;
  }

  /// The display aspect ratio of the secondary camera, accounting for
  /// sensor orientation.
  double get secondaryAspectRatio {
    final swapped = secondaryOrientation == 90 || secondaryOrientation == 270;
    final w = swapped ? secondaryHeight : secondaryWidth;
    final h = swapped ? secondaryWidth : secondaryHeight;
    return h > 0 ? w / h : 16 / 9;
  }

  @override
  List<Object?> get props => [
    primary,
    secondary,
    primaryOrientation,
    secondaryOrientation,
    primaryWidth,
    primaryHeight,
    secondaryWidth,
    secondaryHeight,
    texturesAreUpright,
  ];
}
