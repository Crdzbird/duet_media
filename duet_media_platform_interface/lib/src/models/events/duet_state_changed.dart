part of '../duet_capture_event.dart';

/// The session state has changed.
final class StateChanged extends DuetCaptureEvent {
  /// Creates a [StateChanged].
  const StateChanged({required this.stateName});

  /// The new state name as a string.
  final String stateName;

  @override
  List<Object?> get props => [stateName];
}
