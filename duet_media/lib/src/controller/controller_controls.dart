import 'dart:ui' show Offset;

import 'package:duet_media/src/controller/controller_analysis.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Changes zoom, torch, focus and exposure, and keeps them in the value.
abstract class ControllerControls extends ControllerAnalysis {
  /// Sets zoom (optionally ramped); tracked in `DuetCameraValue.zoom`.
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp}) async {
    await media.setZoom(zoom, cameraId: cameraId, ramp: ramp);
    update((v) => v.copyWith(zoom: zoom));
  }

  /// Toggles the torch; tracked in `DuetCameraValue.torchEnabled`.
  Future<void> setTorch({required bool enabled, String? cameraId}) async {
    await media.setTorch(enabled, cameraId: cameraId);
    update((v) => v.copyWith(torchEnabled: enabled));
  }

  /// Sets the exposure-compensation offset in EV stops; tracked in
  /// `DuetCameraValue.exposureOffset`.
  Future<void> setExposureOffset(double offset, {String? cameraId}) async {
    await media.setExposureOffset(offset, cameraId: cameraId);
    update((v) => v.copyWith(exposureOffset: offset));
  }

  /// Sets the focus metering point (null resets).
  Future<void> setFocusPoint(Offset? point, {String? cameraId}) =>
      media.setFocusPoint(point, cameraId: cameraId);

  /// Sets the exposure metering point (null resets).
  Future<void> setExposurePoint(Offset? point, {String? cameraId}) =>
      media.setExposurePoint(point, cameraId: cameraId);

  /// Locks/releases focus; tracked in `DuetCameraValue.focusLocked`.
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId}) async {
    await media.setFocusMode(mode, cameraId: cameraId);
    update((v) => v.copyWith(focusLocked: mode == DuetFocusMode.locked));
  }

  /// Locks/releases exposure; tracked in
  /// `DuetCameraValue.exposureLocked`.
  Future<void> setExposureMode(
    DuetExposureMode mode, {
    String? cameraId,
  }) async {
    await media.setExposureMode(mode, cameraId: cameraId);
    update((v) => v.copyWith(exposureLocked: mode == DuetExposureMode.locked));
  }
}
