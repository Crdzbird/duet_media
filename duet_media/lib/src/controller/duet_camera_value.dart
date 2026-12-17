import 'package:duet_media/src/controller/camera_value_checks.dart';
import 'package:duet_media/src/controller/camera_value_copy.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/foundation.dart' show immutable;

/// Immutable snapshot of everything a camera UI renders, published by
/// `DuetCameraController`.
///
/// [state] is what native code reports, so a recording that a detection
/// started or that heat stopped shows here like a manual one. Control fields
/// ([zoom], [torchEnabled], ...) hold the last value the controller sent.
@immutable
class DuetCameraValue with CameraValueChecks, CameraValueCopy {
  /// Creates a snapshot.
  const DuetCameraValue({
    this.isInitialized = false,
    this.textureIds,
    this.capabilities,
    this.activeCameraId,
    this.state = const DuetUninitialized(),
    this.isAnalyzing = false,
    this.isStreaming = false,
    this.zoom = 1.0,
    this.torchEnabled = false,
    this.exposureOffset = 0.0,
    this.focusLocked = false,
    this.exposureLocked = false,
    this.deviceRotationDegrees = 0,
    this.lastError,
    this.lastInfo,
    this.lastPhotoPath,
    this.lastVideoPath,
    this.lastVideo,
  });

  /// The state before `DuetCameraController.initialize` completes.
  const DuetCameraValue.uninitialized() : this();

  /// Whether `DuetCameraController.initialize` has completed.
  final bool isInitialized;

  /// Texture ids for `DuetCameraPreview` / `Texture` widgets (null until
  /// initialized).
  final DuetTextureIds? textureIds;

  /// Device capabilities queried during initialize.
  @override
  final DuetDeviceCapabilities? capabilities;

  /// The camera a single-mode session currently runs (kept current by
  /// `DuetCameraController.switchCamera`); the back camera id in dual
  /// mode.
  @override
  final String? activeCameraId;

  /// The state of the session, as native code reports it.
  @override
  final DuetRecordingState state;

  /// Whether the frame analysis was started and not stopped again. Stays true
  /// after `stopPreview`, because the analysis goes on with the next preview.
  final bool isAnalyzing;

  /// The same as [isAnalyzing], for the frame streaming.
  final bool isStreaming;

  /// The last zoom level sent (the target while a ramp is in flight).
  final double zoom;

  /// The last torch state sent.
  final bool torchEnabled;

  /// The last exposure-compensation offset sent, in EV stops.
  final double exposureOffset;

  /// Whether focus is locked (`DuetCameraController.setFocusMode`).
  final bool focusLocked;

  /// Whether exposure is locked (`DuetCameraController.setExposureMode`).
  final bool exposureLocked;

  /// The display rotation in degrees: 0, 90, 180 or 270.
  final int deviceRotationDegrees;

  /// The most recent error, until `DuetCameraController.clearError`. Errors
  /// that end the session also show in [state] as [DuetError].
  final CaptureError? lastError;

  /// The most recent informational notice (e.g. thermal degradation).
  final CaptureInfo? lastInfo;

  /// Path of the most recent photo (manual, auto or detection-triggered).
  final String? lastPhotoPath;

  /// Path of the most recent finalized recording.
  final String? lastVideoPath;

  /// The most recent finalized recording, with its poster image and camera.
  final VideoFileReady? lastVideo;
}
