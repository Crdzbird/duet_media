import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart';

import 'fake_host_api.dart';

/// A [FakeHostApi] without a microphone and without zoom.
final class RefusingHostApi extends FakeHostApi {
  @override
  Future<void> startRecording(
    String? outputDirectory,
    int? videoBitrate,
    int? maxDurationMs,
    bool? audioEnabled,
    String? videoCodec,
    String? engine,
    double? timelapseSpeed,
    ApiCompositeConfig? composite,
    ApiBackgroundRecordingConfig? background,
  ) async => throw PlatformException(code: 'permission_denied');

  @override
  Future<void> setZoom(double zoom, String? cameraId, int? rampMs) async =>
      throw PlatformException(code: 'unsupported');
}
