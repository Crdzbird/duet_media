import 'dart:async';

/// Runs [calls] without reporting their failures as events.
///
/// A failed call arrives in the stream of events, because an app often only
/// listens there. That is wrong for calls nobody asked for, such as the zoom of
/// a pinch on a camera without zoom. They still throw.
T quietly<T>(T Function() calls) =>
    runZoned(calls, zoneValues: const {_key: true});

/// Whether the code that runs now is inside of [quietly].
bool get isQuiet => Zone.current[_key] == true;

const _key = #duetMediaQuietCalls;
