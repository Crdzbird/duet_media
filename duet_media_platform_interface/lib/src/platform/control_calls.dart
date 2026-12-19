import 'dart:ui' show Offset;

import 'package:duet_media_platform_interface/src/models/models.dart';

/// The live controls of a camera.
abstract interface class ControlCalls {
  /// Turns the torch on or off.
  ///
  /// [cameraId] selects the camera in dual mode (null = the camera that
  /// has a torch, typically back). Emits a [CaptureError] event if the
  /// camera has no flash unit.
  Future<void> setTorch(bool enabled, {String? cameraId});

  /// Sets the zoom level, clamped to the camera's supported range.
  ///
  /// A non-null [ramp] animates to the target over that duration instead
  /// of jumping (the future resolves when the ramp has started).
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp});

  /// Sets the auto-focus/metering point in normalized preview coordinates
  /// (0.0-1.0, x right, y down, relative to the upright preview).
  ///
  /// A null [point] resets to continuous auto-focus. [cameraId] selects
  /// the camera in dual mode (null = primary).
  Future<void> setFocusPoint(Offset? point, {String? cameraId});

  /// Sets the auto-exposure metering point (same coordinate contract as
  /// [setFocusPoint]). A null [point] resets to default metering.
  Future<void> setExposurePoint(Offset? point, {String? cameraId});

  /// Sets the exposure-compensation offset in EV stops, clamped (and on
  /// Android quantized to the step) to the camera's supported range -
  /// see [DuetCameraDescription.minExposureOffset] /
  /// [DuetCameraDescription.maxExposureOffset]. 0.0 resets.
  Future<void> setExposureOffset(double offset, {String? cameraId});

  /// Locks or releases the focus at its current lens position.
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId});

  /// Locks or releases the auto-exposure at its current values.
  Future<void> setExposureMode(DuetExposureMode mode, {String? cameraId});
}
