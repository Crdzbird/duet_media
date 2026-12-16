part of '../duet_capture_event.dart';

/// An error occurred during capture.
final class CaptureError extends DuetCaptureEvent {
  /// Creates a [CaptureError].
  const CaptureError({required this.message, this.code, this.cameraId});

  /// Human-readable error description.
  final String message;

  /// Optional machine-readable error code.
  final String? code;

  /// The camera that experienced the error, if applicable.
  final String? cameraId;

  @override
  List<Object?> get props => [message, code, cameraId];
}
