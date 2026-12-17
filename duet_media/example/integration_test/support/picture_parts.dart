import 'dart:math';

import 'package:duet_media/duet_media.dart';

/// Where a composite video shows the main camera, and which part of it.
final class PictureParts {
  const PictureParts._(this.video, this.photo);

  /// The parts for [layout] in a video that [isTall] or wide. A split video
  /// shows the middle of the camera picture in its first half, and an inset
  /// covers the bottom of the main picture.
  factory PictureParts.of(DuetCompositeLayout layout, {required bool isTall}) =>
      switch (layout) {
        DuetCompositeLayout.pictureInPicture => const PictureParts._(
          _top,
          _top,
        ),
        DuetCompositeLayout.sideBySide when isTall => const PictureParts._(
          Rectangle(0, 0, 1, 0.5),
          Rectangle(0, 0.25, 1, 0.5),
        ),
        DuetCompositeLayout.sideBySide => const PictureParts._(
          Rectangle(0, 0, 0.5, 1),
          Rectangle(0.25, 0, 0.5, 1),
        ),
      };

  static const _top = Rectangle<double>(0, 0, 1, 0.4);

  /// The part of the video that shows the main camera.
  final Rectangle<double> video;

  /// The same part of the scene in a photo of that camera.
  final Rectangle<double> photo;
}
