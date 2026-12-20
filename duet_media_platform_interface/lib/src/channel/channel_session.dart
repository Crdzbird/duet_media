import 'package:duet_media_platform_interface/src/channel/channel_platform.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/camera_mode.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/device_capabilities.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/resolution_config.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/texture_ids.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';
import 'package:flutter/services.dart' show PlatformException;

/// The session calls over the platform channel.
mixin ChannelSession on ChannelPlatform {
  @override
  Future<DuetDeviceCapabilities> queryDeviceCapabilities() async {
    final result = await send(hostApi.queryDeviceCapabilities);
    return result.toModel();
  }

  @override
  Future<DuetTextureIds> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
    bool audioEnabled = true,
  }) async {
    events.connect();
    try {
      final result = await send(
        () => hostApi.initialize(
          mode.toApi(),
          primaryResolution?.toApi(),
          secondaryResolution?.toApi(),
          previewEnabled,
          audioEnabled,
        ),
      );
      events.session.change(const DuetInitialized());
      return result.toModel();
    } on PlatformException catch (e) {
      events.session.change(
        DuetError(message: e.message ?? 'initialize failed', code: e.code),
      );
      rethrow;
    }
  }

  /// Starts the preview. A recording that kept running in the background stays
  /// a recording: an app calls this when it comes back.
  @override
  Future<void> startPreview() => run(
    hostApi.startPreview,
    onSuccess: switch (state) {
      DuetRecording() || DuetPaused() => null,
      _ => const DuetPreviewing(),
    },
  );

  @override
  Future<void> switchCamera(String cameraId) =>
      send(() => hostApi.switchCamera(cameraId));

  @override
  Future<void> stopPreview() =>
      run(hostApi.stopPreview, onSuccess: const DuetInitialized());

  @override
  Future<void> dispose() async {
    try {
      await hostApi.disposeCamera();
    } finally {
      events.suspension.disable();
      events.session.change(const DuetUninitialized());
      events.disconnect();
    }
  }

  @override
  DuetRecordingState get state => events.session.current;

  @override
  Stream<DuetRecordingState> get stateStream {
    events.connect();
    return events.session.changes;
  }

  @override
  Stream<DuetCaptureEvent> get captureEventStream {
    events.connect();
    return events.captures;
  }

  @override
  Stream<int> get deviceRotationStream {
    events.connect();
    return events.rotations;
  }

  @override
  int? get deviceRotation => events.rotation;
}
