import 'dart:async';

/// Maps [source] through [convert] behind ONE upstream subscription and
/// shares the result with every listener.
///
/// `source.map(convert)` on a broadcast source runs [convert] once per
/// listener per event. For a stateful [convert] (a tracker, a zone monitor)
/// that advances the state several times per frame and hands each listener
/// a different answer. This subscribes upstream when the first listener
/// arrives, cancels when the last one leaves, and drops events for which
/// [convert] returns null.
Stream<R> sharedMappedStream<T, R extends Object>(
  Stream<T> source,
  R? Function(T event) convert,
) {
  StreamSubscription<T>? upstream;
  late final StreamController<R> shared;
  shared = StreamController<R>.broadcast(
    onListen: () {
      upstream = source.listen(
        (event) {
          final mapped = convert(event);
          if (mapped != null) shared.add(mapped);
        },
        onError: shared.addError,
        onDone: shared.close,
      );
    },
    onCancel: () async {
      final cancelled = upstream?.cancel();
      upstream = null;
      await cancelled;
    },
  );
  return shared.stream;
}
