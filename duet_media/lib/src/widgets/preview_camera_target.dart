import 'dart:ui' show Offset;

import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetExposureMode, DuetFocusMode, quietly;

/// Where a `DuetCameraPreview` sends its gestures: through the bound
/// [controller] when there is one, so the controller's tracked value stays
/// current, and straight to [media] otherwise.
///
/// A gesture handler builds one of these before its first `await`, so every
/// call of one gesture reaches the same camera even when the preview is
/// rebuilt with a different one midway. A gesture that the camera refuses is no
/// error for the app, so its calls are made [quietly].
final class PreviewCameraTarget {
  /// Creates a target for the camera identified by [cameraId] (null is the
  /// primary camera).
  const factory PreviewCameraTarget({
    required DuetMedia media,
    DuetCameraController? controller,
    String? cameraId,
  }) = PreviewCameraTarget._;

  const PreviewCameraTarget._({
    required this.media,
    this.controller,
    this.cameraId,
  });

  /// The facade used when no controller is bound.
  final DuetMedia media;

  /// The controller whose tracked value the gestures keep current.
  final DuetCameraController? controller;

  /// The camera the gestures drive (null is the primary camera).
  final String? cameraId;

  /// The zoom the controller last tracked for the primary camera, or null
  /// when there is no controller or this target is a secondary camera (the
  /// controller tracks a single zoom value).
  double? get trackedZoom => cameraId == null ? controller?.value.zoom : null;

  /// Sets the zoom level.
  Future<void> setZoom(double zoom) => quietly(
    () =>
        controller?.setZoom(zoom, cameraId: cameraId) ??
        media.setZoom(zoom, cameraId: cameraId),
  );

  /// Moves the focus metering point.
  Future<void> setFocusPoint(Offset point) =>
      quietly(() => media.setFocusPoint(point, cameraId: cameraId));

  /// Moves the exposure metering point.
  Future<void> setExposurePoint(Offset point) =>
      quietly(() => media.setExposurePoint(point, cameraId: cameraId));

  /// Locks or releases focus and exposure together.
  Future<void> setLocked({required bool locked}) =>
      quietly(() => _setLocked(locked: locked));

  Future<void> _setLocked({required bool locked}) async {
    final focus = locked ? DuetFocusMode.locked : DuetFocusMode.auto;
    final exposure = locked ? DuetExposureMode.locked : DuetExposureMode.auto;
    final bound = controller;
    if (bound != null) {
      await bound.setFocusMode(focus, cameraId: cameraId);
      await bound.setExposureMode(exposure, cameraId: cameraId);
      return;
    }
    await media.setFocusMode(focus, cameraId: cameraId);
    await media.setExposureMode(exposure, cameraId: cameraId);
  }
}
