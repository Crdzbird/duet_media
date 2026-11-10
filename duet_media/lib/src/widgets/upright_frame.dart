import 'dart:math' as math;
import 'dart:ui';

/// Converts between texture space (what a preview overlay paints in) and
/// display space (what the user sees once the preview has rotated the
/// texture clockwise by [quarterTurns] and then, when [mirrored], flipped
/// it horizontally).
final class UprightFrame {
  /// Creates the conversion for a texture of [textureSize].
  const factory UprightFrame({
    required Size textureSize,
    required int quarterTurns,
    required bool mirrored,
  }) = UprightFrame._;

  const UprightFrame._({
    required this.textureSize,
    required this.quarterTurns,
    required this.mirrored,
  });

  /// Size of the overlay canvas, before rotation.
  final Size textureSize;

  /// Clockwise quarter turns the preview applies.
  final int quarterTurns;

  /// Whether the preview flips horizontally after rotating.
  final bool mirrored;

  int get _turns => quarterTurns % 4;

  /// Size of the texture as displayed.
  Size get displaySize => _turns.isOdd ? textureSize.flipped : textureSize;

  /// Maps a texture-space point to display space.
  Offset toDisplay(Offset point) {
    final width = textureSize.width;
    final height = textureSize.height;
    final rotated = switch (_turns) {
      1 => Offset(height - point.dy, point.dx),
      2 => Offset(width - point.dx, height - point.dy),
      3 => Offset(point.dy, width - point.dx),
      _ => point,
    };
    if (!mirrored) return rotated;
    return Offset(displaySize.width - rotated.dx, rotated.dy);
  }

  /// Maps a display-space point back to texture space.
  Offset toTexture(Offset point) {
    final width = textureSize.width;
    final height = textureSize.height;
    final upright = mirrored
        ? Offset(displaySize.width - point.dx, point.dy)
        : point;
    return switch (_turns) {
      1 => Offset(upright.dy, height - upright.dx),
      2 => Offset(width - upright.dx, height - upright.dy),
      3 => Offset(width - upright.dy, upright.dx),
      _ => upright,
    };
  }

  /// The display-space bounds of a texture-space [rect].
  Rect toDisplayRect(Rect rect) =>
      Rect.fromPoints(toDisplay(rect.topLeft), toDisplay(rect.bottomRight));

  /// Moves [canvas] so its origin sits at [displayPoint] and its axes run
  /// display-right and display-down, so whatever is painted next reads
  /// upright on screen. Wrap the call in `save` and `restore`.
  void alignCanvas(Canvas canvas, Offset displayPoint) {
    final origin = toTexture(displayPoint);
    canvas
      ..translate(origin.dx, origin.dy)
      ..rotate(-_turns * math.pi / 2)
      ..scale(mirrored ? -1 : 1, 1);
  }
}
