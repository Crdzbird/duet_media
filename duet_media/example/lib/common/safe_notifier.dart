import 'package:flutter/foundation.dart';

/// A [ValueNotifier] that ignores values set after [dispose].
///
/// Camera calls are asynchronous, so one can finish after the page that
/// started it was closed. Features extend this class instead of checking
/// for that after every `await`.
abstract base class SafeNotifier<T> extends ValueNotifier<T> {
  SafeNotifier(super._value);

  bool _disposed = false;

  /// Whether the page that used this is gone.
  @protected
  bool get isDisposed => _disposed;

  @override
  set value(T next) {
    if (_disposed) return;
    super.value = next;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
