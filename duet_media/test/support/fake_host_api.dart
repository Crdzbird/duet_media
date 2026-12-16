import 'dart:async';

import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart';

/// A host API that answers the calls these tests make without a platform
/// channel, records what it was asked, and can be told to fail or stall.
final class FakeHostApi extends DuetMediaHostApi {
  /// Every `setAnalysisSuspended` argument, in call order.
  final List<bool> suspendCalls = [];

  /// Every `setZoom` level, in call order.
  final List<double> zoomCalls = [];

  /// Every `switchCamera` id, in call order.
  final List<String> switchCalls = [];

  /// Thrown by `stopRecording` when set.
  PlatformException? stopRecordingError;

  /// Number of upcoming `startPreview` calls that fail.
  int failingPreviewStarts = 0;

  /// When set, `switchCamera` and `setFocusPoint` wait for it.
  Completer<void>? gate;

  @override
  Future<ApiDeviceCapabilities> queryDeviceCapabilities() async =>
      ApiDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: ApiResolutionPreset.values.first,
        cameras: [],
      );

  @override
  Future<ApiTextureIds> initialize(
    ApiCameraMode mode,
    ApiResolutionConfig? primaryResolution,
    ApiResolutionConfig? secondaryResolution,
    bool? previewEnabled,
  ) async => ApiTextureIds(primary: 1);

  @override
  Future<void> startPreview() async {
    if (failingPreviewStarts == 0) return;
    failingPreviewStarts--;
    throw PlatformException(code: 'session_error');
  }

  @override
  Future<void> disposeCamera() async {}

  @override
  Future<void> stopRecording() async {
    final error = stopRecordingError;
    if (error != null) throw error;
  }

  @override
  Future<void> startFrameAnalysis(ApiFrameAnalysisConfig config) async {}

  @override
  Future<void> stopFrameAnalysis() async {}

  @override
  Future<void> setAnalysisSuspended(bool suspended) async =>
      suspendCalls.add(suspended);

  @override
  Future<void> setZoom(
    double zoom,
    String? cameraId,
    int? rampDurationMs,
  ) async => zoomCalls.add(zoom);

  @override
  Future<void> switchCamera(String cameraId) async {
    switchCalls.add(cameraId);
    await gate?.future;
  }

  @override
  Future<void> setFocusPoint(double? x, double? y, String? cameraId) async {
    await gate?.future;
  }

  @override
  Future<void> setExposurePoint(
    double? x,
    double? y,
    String? cameraId,
  ) async {}
}
