import 'package:duet_media/src/widgets/duet_preview_fit.dart';
import 'package:flutter/widgets.dart';

/// Gives [child] the shape of the camera image inside the space there is.
final class PreviewFrame extends StatelessWidget {
  /// Creates a frame of [aspectRatio], which is width over height.
  const factory PreviewFrame({
    required double aspectRatio,
    required DuetPreviewFit fit,
    required Widget child,
    Key? key,
  }) = PreviewFrame._;

  const PreviewFrame._({
    required this.aspectRatio,
    required this.fit,
    required this.child,
    super.key,
  });

  /// Width over height of the image.
  final double aspectRatio;

  /// Whether the image may be cut to fill the space.
  final DuetPreviewFit fit;

  /// The image.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shaped = AspectRatio(aspectRatio: aspectRatio, child: child);
    if (fit == DuetPreviewFit.contain) return shaped;
    return LayoutBuilder(
      builder: (context, constraints) {
        final space = constraints.biggest;
        if (!space.isFinite) return shaped;
        final isWider = space.aspectRatio > aspectRatio;
        final width = isWider ? space.width : space.height * aspectRatio;
        final height = isWider ? space.width / aspectRatio : space.height;
        return ClipRect(
          child: OverflowBox(
            maxWidth: width,
            maxHeight: height,
            minWidth: width,
            minHeight: height,
            child: child,
          ),
        );
      },
    );
  }
}
