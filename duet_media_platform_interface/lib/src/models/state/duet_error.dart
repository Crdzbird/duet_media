part of '../duet_recording_state.dart';

/// An error occurred during the session.
final class DuetError extends DuetRecordingState {
  /// Creates a [DuetError].
  const DuetError({required this.message, this.code});

  /// Human-readable error description.
  final String message;

  /// Optional machine-readable error code.
  final String? code;

  @override
  List<Object?> get props => [message, code];
}
