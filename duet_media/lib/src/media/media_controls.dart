import 'dart:ui' show Offset;

import 'package:duet_media/src/media/media_streaming.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Changes zoom, torch, focus and exposure while the camera runs.
abstract class MediaControls extends MediaStreaming {
  /// Turns the torch on or off.
  ///
  /// [cameraId] selects the camera in dual mode (null = the camera that
  /// has a torch, typically back). Emits a [CaptureError] event if the
  /// camera has no flash unit.
  Future<void> setTorch(bool enabled, {String? cameraId}) =>
      platform.setTorch(enabled, cameraId: cameraId);

  /// Sets the zoom level (1.0 = no zoom), clamped to the camera's
  /// supported range. [cameraId] selects the camera in dual mode
  /// (null = primary).
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp}) =>
      platform.setZoom(zoom, cameraId: cameraId, ramp: ramp);

  /// Sets the auto-focus/metering point in normalized preview
  /// coordinates (0.0-1.0, x right, y down, relative to the upright
  /// preview) - e.g. from a tap on the preview.
  ///
  /// A null [point] resets to continuous auto-focus. [cameraId] selects
  /// the camera in dual mode (null = primary).
  Future<void> setFocusPoint(Offset? point, {String? cameraId}) =>
      platform.setFocusPoint(point, cameraId: cameraId);

  /// Sets the auto-exposure metering point (same coordinate contract as
  /// [setFocusPoint]). A null [point] resets to default metering.
  Future<void> setExposurePoint(Offset? point, {String? cameraId}) =>
      platform.setExposurePoint(point, cameraId: cameraId);

  /// Sets the exposure-compensation offset in EV stops (0.0 resets).
  ///
  /// The value is clamped - and on Android quantized to
  /// [DuetCameraDescription.exposureOffsetStep] - to the camera's
  /// supported range ([DuetCameraDescription.minExposureOffset] /
  /// [DuetCameraDescription.maxExposureOffset]). [cameraId] selects the
  /// camera in dual mode (null = primary).
  Future<void> setExposureOffset(double offset, {String? cameraId}) =>
      platform.setExposureOffset(offset, cameraId: cameraId);

  /// Locks ([DuetFocusMode.locked]) or releases ([DuetFocusMode.auto])
  /// the focus at its current lens position - e.g. after focusing on a
  /// subject via [setFocusPoint], lock to keep it sharp through scene
  /// changes. `DuetCameraPreview` wires this to long-press by default.
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId}) =>
      platform.setFocusMode(mode, cameraId: cameraId);

  /// Locks ([DuetExposureMode.locked]) or releases
  /// ([DuetExposureMode.auto]) the auto-exposure at its current values.
  Future<void> setExposureMode(DuetExposureMode mode, {String? cameraId}) =>
      platform.setExposureMode(mode, cameraId: cameraId);
}
