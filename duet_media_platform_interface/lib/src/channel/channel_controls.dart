import 'dart:ui' show Offset;

import 'package:duet_media_platform_interface/src/channel/channel_platform.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// The camera controls over the platform channel.
mixin ChannelControls on ChannelPlatform {
  @override
  Future<void> setTorch(bool enabled, {String? cameraId}) =>
      hostApi.setTorch(enabled, cameraId);

  @override
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp}) =>
      hostApi.setZoom(zoom, cameraId, ramp?.inMilliseconds);

  @override
  Future<void> setFocusPoint(Offset? point, {String? cameraId}) =>
      hostApi.setFocusPoint(point?.dx, point?.dy, cameraId);

  @override
  Future<void> setExposurePoint(Offset? point, {String? cameraId}) =>
      hostApi.setExposurePoint(point?.dx, point?.dy, cameraId);

  @override
  Future<void> setExposureOffset(double offset, {String? cameraId}) =>
      hostApi.setExposureOffset(offset, cameraId);

  @override
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId}) =>
      hostApi.setFocusMode(mode.name, cameraId);

  @override
  Future<void> setExposureMode(DuetExposureMode mode, {String? cameraId}) =>
      hostApi.setExposureMode(mode.name, cameraId);
}
