part of '../duet_capture_event.dart';

/// A non-error notice from the native session - e.g. thermal degradation
/// engaging ("analysis cadence reduced under thermal pressure") or an iOS
/// system-pressure frame-rate reduction. Informational only: the session
/// keeps running; no action is required.
final class CaptureInfo extends DuetCaptureEvent {
  /// Creates a [CaptureInfo].
  const CaptureInfo({required this.message, this.cameraId, this.previewSize});

  /// Human-readable description of what the session adjusted or observed.
  final String message;

  /// The camera concerned, when the notice is camera-specific.
  final String? cameraId;

  /// The new size of the preview of [cameraId], when this is about that: the
  /// other camera after a flip can have another shape, and a dual session can
  /// go smaller. `DuetCameraController` takes it over by itself.
  final ({int width, int height})? previewSize;

  @override
  List<Object?> get props => [message, cameraId, previewSize];
}
