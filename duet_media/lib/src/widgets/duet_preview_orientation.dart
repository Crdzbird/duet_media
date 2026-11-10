import 'package:flutter/widgets.dart';

/// The display transform a `DuetCameraPreview` applies to its texture,
/// published to the preview's overlay.
///
/// Overlay content is painted in texture space, inside the preview's
/// rotation and mirror, which is what lines detection boxes up with the
/// pixels. Anything that has to read upright on screen (label text, icons)
/// must undo that transform, and this is how an overlay learns what it is:
///
/// ```dart
/// final orientation = DuetPreviewOrientation.maybeOf(context);
/// final turns = orientation?.quarterTurns ?? 0;
/// ```
///
/// `DuetDetectionOverlay` and `DuetAnimatedDetectionOverlay` read it
/// themselves; custom overlays can do the same.
final class DuetPreviewOrientation extends InheritedWidget {
  /// Publishes the preview transform to [child].
  const factory DuetPreviewOrientation({
    required int quarterTurns,
    required bool mirrored,
    required Widget child,
    Key? key,
  }) = DuetPreviewOrientation._;

  const DuetPreviewOrientation._({
    required this.quarterTurns,
    required this.mirrored,
    required super.child,
    super.key,
  });

  /// Clockwise quarter turns applied to the texture (0 to 3).
  final int quarterTurns;

  /// Whether the preview is flipped horizontally after the rotation.
  final bool mirrored;

  /// The nearest preview transform, or null outside a `DuetCameraPreview`.
  static DuetPreviewOrientation? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DuetPreviewOrientation>();

  @override
  bool updateShouldNotify(DuetPreviewOrientation oldWidget) =>
      quarterTurns != oldWidget.quarterTurns || mirrored != oldWidget.mirrored;
}
