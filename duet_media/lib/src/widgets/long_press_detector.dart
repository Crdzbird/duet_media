import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout, kTouchSlop;
import 'package:flutter/widgets.dart';

/// Detects a one-finger long-press from raw pointer events.
///
/// A long-press recognizer would compete in the gesture arena and take the
/// first pointer from a starting pinch. Raw events come from a [Listener]
/// outside the arena, so pinch and tap keep working.
final class LongPressDetector {
  /// Creates a detector that calls [onLongPress] with the pressed point.
  factory LongPressDetector({required ValueChanged<Offset> onLongPress}) =
      LongPressDetector._;

  LongPressDetector._({required this.onLongPress});

  /// Receives the pressed point, in the listener's own coordinates.
  final ValueChanged<Offset> onLongPress;

  int _downPointers = 0;
  Timer? _timer;
  Offset? _origin;
  bool _ownsNextTap = false;

  /// Handles a new pointer. When [isEnabled] is false no press starts. A
  /// second finger means a pinch and ends a running press.
  ///
  /// The first finger also forgets an earlier long-press whose tap never
  /// came, so it cannot swallow the tap of this press.
  void onPointerDown(PointerDownEvent event, {required bool isEnabled}) {
    _downPointers++;
    _timer?.cancel();
    if (_downPointers == 1) _ownsNextTap = false;
    if (!isEnabled || _downPointers != 1) return;
    _origin = event.localPosition;
    _timer = Timer(kLongPressTimeout, _onTimeout);
  }

  void _onTimeout() {
    final origin = _origin;
    if (origin == null || _downPointers != 1) return;
    _ownsNextTap = true;
    onLongPress(origin);
  }

  /// Ends the press when the pointer moves too far, as in a drag or pinch.
  void onPointerMove(PointerMoveEvent event) {
    final origin = _origin;
    if (origin == null) return;
    if ((event.localPosition - origin).distance > kTouchSlop) _timer?.cancel();
  }

  /// Handles a pointer that was lifted or cancelled.
  void onPointerEnd(PointerEvent event) {
    _downPointers = (_downPointers - 1).clamp(0, 8);
    _timer?.cancel();
    _origin = null;
  }

  /// Whether the tap that just ended belongs to a long-press and must be
  /// ignored. A tap has no maximum duration, so lifting the finger after a
  /// long-press also reports a tap. Answers true once per long-press.
  bool claimTap() {
    final claimed = _ownsNextTap;
    _ownsNextTap = false;
    return claimed;
  }

  /// Stops waiting for a long-press.
  void dispose() => _timer?.cancel();
}
