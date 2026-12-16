import 'package:flutter/widgets.dart';

/// The animated ring shown where the user tapped to focus. Place it in a
/// [Stack] that fills the preview.
final class FocusRing extends StatelessWidget {
  /// Creates a ring centered on [position].
  const factory FocusRing({
    required Offset position,
    required Animation<double> animation,
    Key? key,
  }) = FocusRing._;

  const FocusRing._({
    required this.position,
    required this.animation,
    super.key,
  });

  /// Center of the ring, in the preview's own coordinates.
  final Offset position;

  /// Drives the ring from large and clear to its final look.
  final Animation<double> animation;

  static const double _size = 72;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: position.dx - _size / 2,
      top: position.dy - _size / 2,
      width: _size,
      height: _size,
      child: IgnorePointer(
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.4, end: 1).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: FadeTransition(
            opacity: Tween<double>(begin: 0, end: 1).animate(animation),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFFFFFFF), width: 2),
                boxShadow: const [
                  BoxShadow(color: Color(0x42000000), blurRadius: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
