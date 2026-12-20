import 'package:duet_media/src/controller/capture_error_of.dart';
import 'package:duet_media/src/controller/controller_streams.dart';
import 'package:duet_media/src/controller/session_request.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Opens, previews and reopens the cameras.
abstract class ControllerSession extends ControllerStreams {
  SessionRequest? _last;

  /// Queries capabilities, initializes the session, and starts mirroring
  /// the platform streams into [value].
  ///
  /// [mode] follows `DuetMedia.initialize`. On failure the error is
  /// rethrown after being recorded in `DuetCameraValue.lastError`.
  Future<void> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
    bool audioEnabled = true,
  }) async {
    takeCamera();
    listen();
    try {
      final capabilities = await media.queryDeviceCapabilities();
      final ids = await media.initialize(
        mode: mode,
        primaryResolution: primaryResolution,
        secondaryResolution: secondaryResolution,
        previewEnabled: previewEnabled,
        audioEnabled: audioEnabled,
      );
      await closeIfDisposed();
      final activeId = switch (mode) {
        SingleCameraMode(:final cameraId) => cameraId,
        DualCameraMode(:final backCameraId) => backCameraId,
      };
      _last = (
        mode: mode,
        primaryResolution: primaryResolution,
        secondaryResolution: secondaryResolution,
        previewEnabled: previewEnabled,
        audioEnabled: audioEnabled,
      );
      update(
        (v) => v.copyWith(
          isInitialized: true,
          textureIds: ids,
          capabilities: capabilities,
          activeCameraId: activeId,
          state: media.state,
        ),
      );
    } on Exception catch (e) {
      update((v) => v.copyWith(lastError: captureErrorOf(e)));
      rethrow;
    }
  }

  /// Tears the native session down and re-runs the last successful
  /// [initialize] - the hard-recovery step after a fatal camera loss
  /// (see `DuetCameraRecovery`). The controller stays usable throughout;
  /// [value] passes through an uninitialized snapshot while the session
  /// rebuilds. Throws [StateError] when [initialize] never succeeded.
  Future<void> reinitialize() async {
    final last = _last;
    if (last == null) {
      throw StateError('reinitialize() before a successful initialize()');
    }
    await media.dispose();
    update(
      (v) => v.copyWith(
        isInitialized: false,
        textureIds: null,
        state: const DuetUninitialized(),
        isAnalyzing: false,
        isStreaming: false,
        zoom: 1,
        torchEnabled: false,
        exposureOffset: 0,
        focusLocked: false,
        exposureLocked: false,
      ),
    );
    await initialize(
      mode: last.mode,
      primaryResolution: last.primaryResolution,
      secondaryResolution: last.secondaryResolution,
      previewEnabled: last.previewEnabled,
      audioEnabled: last.audioEnabled,
    );
  }

  /// Starts the camera preview.
  Future<void> startPreview() => media.startPreview();

  /// Stops the camera preview.
  Future<void> stopPreview() => media.stopPreview();
}
