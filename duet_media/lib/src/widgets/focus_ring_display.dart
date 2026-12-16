import 'dart:async';

import 'package:flutter/widgets.dart';

/// Decides where the focus ring shows and hides it after a moment.
///
/// Create it in `initState`: created any later, it could be built for the
/// first time during unmount, when no ticker can be made.
final class FocusRingDisplay {
  /// Creates a hidden ring. [onChanged] runs when [position] changes.
  factory FocusRingDisplay({
    required TickerProvider vsync,
    required VoidCallback onChanged,
  }) = FocusRingDisplay._;

  FocusRingDisplay._({required TickerProvider vsync, required this.onChanged})
    : _animation = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 350),
      );

  /// Runs when [position] changes.
  final VoidCallback onChanged;

  final AnimationController _animation;
  Offset? _position;
  Timer? _hideTimer;

  /// Runs once each time the ring appears.
  Animation<double> get animation => _animation;

  /// Where the ring is, or null while it is hidden.
  Offset? get position => _position;

  /// Shows the ring at [position], restarting it when it is already there.
  void showAt(Offset position) {
    _hideTimer?.cancel();
    _moveTo(position);
    _animation.forward(from: 0);
    _hideTimer = Timer(const Duration(milliseconds: 900), () => _moveTo(null));
  }

  void _moveTo(Offset? position) {
    _position = position;
    onChanged();
  }

  /// Stops the animation and the timer.
  void dispose() {
    _hideTimer?.cancel();
    _animation.dispose();
  }
}
