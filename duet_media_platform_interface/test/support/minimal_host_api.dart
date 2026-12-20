import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart';

/// Answers only the calls the stream-lifetime tests make, and records
/// every idle-suspension request.
final class MinimalHostApi extends DuetMediaHostApi {
  /// Every `setAnalysisSuspended` argument, including rejected calls.
  final List<bool> suspendCalls = [];

  /// Thrown by `setAnalysisSuspended` when set.
  PlatformException? suspendError;

  @override
  Future<ApiTextureIds> initialize(
    ApiCameraMode mode,
    ApiResolutionConfig? primaryResolution,
    ApiResolutionConfig? secondaryResolution,
    bool? previewEnabled,
    bool? audioEnabled,
  ) async => ApiTextureIds(primary: 1);

  @override
  Future<void> disposeCamera() async {}

  @override
  Future<void> startFrameAnalysis(ApiFrameAnalysisConfig config) async {}

  @override
  Future<void> stopFrameAnalysis() async {}

  @override
  Future<void> setAnalysisSuspended(bool suspended) async {
    suspendCalls.add(suspended);
    final error = suspendError;
    if (error != null) throw error;
  }
}
