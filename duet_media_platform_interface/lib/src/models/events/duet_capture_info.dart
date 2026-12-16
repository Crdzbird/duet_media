part of '../duet_capture_event.dart';

/// A non-error notice from the native session - e.g. thermal degradation
/// engaging ("analysis cadence reduced under thermal pressure") or an iOS
/// system-pressure frame-rate reduction. Informational only: the session
/// keeps running; no action is required.
final class CaptureInfo extends DuetCaptureEvent {
  /// Creates a [CaptureInfo].
  const CaptureInfo({required this.message, this.cameraId});

  /// Human-readable description of what the session adjusted or observed.
  final String message;

  /// The camera concerned, when the notice is camera-specific.
  final String? cameraId;

  @override
  List<Object?> get props => [message, cameraId];
}
