import 'package:equatable/equatable.dart';

/// The lifecycle state of the duet media session.
sealed class DuetRecordingState extends Equatable {
  const DuetRecordingState();

  @override
  List<Object?> get props => const [];
}

/// No camera session exists.
final class DuetUninitialized extends DuetRecordingState {
  /// Creates a [DuetUninitialized].
  const DuetUninitialized();
}

/// Camera is initialized but not previewing.
final class DuetInitialized extends DuetRecordingState {
  /// Creates a [DuetInitialized].
  const DuetInitialized();
}

/// Camera is actively previewing (streaming frames).
final class DuetPreviewing extends DuetRecordingState {
  /// Creates a [DuetPreviewing].
  const DuetPreviewing();
}

/// Camera is recording video to file(s).
final class DuetRecording extends DuetRecordingState {
  /// Creates a [DuetRecording].
  const DuetRecording();
}

/// Recording is paused; can be resumed.
final class DuetPaused extends DuetRecordingState {
  /// Creates a [DuetPaused].
  const DuetPaused();
}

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
