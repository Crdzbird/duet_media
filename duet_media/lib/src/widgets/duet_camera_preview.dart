import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/duet_media.dart';
import 'package:duet_media/src/widgets/duet_camera_preview_state.dart';
import 'package:duet_media/src/widgets/duet_preview_camera.dart';
import 'package:duet_media/src/widgets/duet_preview_fit.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetTextureIds;
import 'package:flutter/widgets.dart';

export 'duet_preview_camera.dart';
export 'duet_preview_fit.dart';

/// Live preview with gestures: pinch to zoom, double-tap to reset the zoom,
/// tap to focus, and long-press to lock focus and exposure.
class DuetCameraPreview extends StatefulWidget {
  /// Creates an interactive camera preview.
  const DuetCameraPreview({
    required this.media,
    required this.textureIds,
    this.controller,
    this.camera = DuetPreviewCamera.primary,
    this.cameraId,
    this.rotationDegrees,
    this.mirror = false,
    this.fit = DuetPreviewFit.contain,
    this.enablePinchZoom = true,
    this.enableTapToFocus = true,
    this.tapAlsoSetsExposure = true,
    this.doubleTapResetsZoom = true,
    this.enableLongPressLock = true,
    this.minZoom = 1.0,
    this.maxZoom = 8.0,
    this.overlay,
    this.onZoomChanged,
    this.onFocusPointSet,
    this.onLockChanged,
    super.key,
  }) : assert(minZoom > 0, 'minZoom must be positive'),
       assert(minZoom <= maxZoom, 'minZoom must not exceed maxZoom');

  /// The plugin instance the gestures drive.
  final DuetMedia media;

  /// When set, the gestures go through it and its value stays current.
  final DuetCameraController? controller;

  /// Texture ids returned by [DuetMedia.initialize].
  final DuetTextureIds textureIds;

  /// Which texture of [textureIds] to render.
  final DuetPreviewCamera camera;

  /// Camera the gestures drive; null is the primary one.
  final String? cameraId;

  /// Clockwise rotation (0/90/180/270); null uses that of [textureIds].
  final int? rotationDegrees;

  /// Mirrors the preview, but not the focus point, for front cameras.
  final bool mirror;

  /// Whether to show the whole image or to fill the space with it.
  final DuetPreviewFit fit;

  /// Enables pinch-to-zoom.
  final bool enablePinchZoom;

  /// Enables tap-to-focus.
  final bool enableTapToFocus;

  /// Whether a focus tap also moves the exposure metering point.
  final bool tapAlsoSetsExposure;

  /// Enables double-tap to reset zoom to 1.0.
  final bool doubleTapResetsZoom;

  /// Enables long-press to lock focus and exposure until the next tap.
  final bool enableLongPressLock;

  /// Lowest pinch zoom; pass the `minZoom` the camera reports.
  final double minZoom;

  /// Highest pinch zoom; pass the `maxZoom` the camera reports.
  final double maxZoom;

  /// Stacked over the image and turned with it, so detection boxes line up.
  final Widget? overlay;

  /// Called whenever a gesture changes the zoom level.
  final ValueChanged<double>? onZoomChanged;

  /// Called with the normalized, un-mirrored point sent to the camera.
  final ValueChanged<Offset>? onFocusPointSet;

  /// Called when the focus and exposure lock engages or releases.
  final ValueChanged<bool>? onLockChanged;

  @override
  State<DuetCameraPreview> createState() => DuetCameraPreviewState();
}
