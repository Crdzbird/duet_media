import 'dart:async';

/// Limits [source] to at most one event per [interval], always keeping
/// the newest: the first event passes straight through, and while the
/// interval is running later events replace each other, so the one
/// delivered when it ends is the latest seen.
///
/// Meant for UI that only needs a recent value (a status line, a counter)
/// from a stream that fires per analyzed frame. The result is a broadcast
/// stream backed by one subscription to [source].
Stream<T> latestEvery<T>(Stream<T> source, Duration interval) {
  StreamSubscription<T>? upstream;
  Timer? window;
  T? held;
  var holding = false;
  late final StreamController<T> shared;

  void closeWindow() {
    window = null;
    if (!holding) return;
    final event = held as T;
    held = null;
    holding = false;
    shared.add(event);
    window = Timer(interval, closeWindow);
  }

  void onEvent(T event) {
    if (window != null) {
      held = event;
      holding = true;
      return;
    }
    shared.add(event);
    window = Timer(interval, closeWindow);
  }

  shared = StreamController<T>.broadcast(
    onListen: () {
      upstream = source.listen(
        onEvent,
        onError: shared.addError,
        onDone: shared.close,
      );
    },
    onCancel: () async {
      window?.cancel();
      window = null;
      holding = false;
      held = null;
      final cancelled = upstream?.cancel();
      upstream = null;
      await cancelled;
    },
  );
  return shared.stream;
}
