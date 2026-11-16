import 'package:equatable/equatable.dart';

/// The size bound of a live frame, in pixels and in sensor orientation.
///
/// Either a long edge, which leaves the short edge to the aspect ratio, or
/// a width and height box the frame has to fit in. The platform never
/// scales up, so a frame can come out smaller than the bound when the
/// camera output is smaller.
final class DuetLiveFrameSize extends Equatable {
  /// Bounds the longest side of the frame to [pixels].
  const factory DuetLiveFrameSize.longEdge(int pixels) =
      DuetLiveFrameSize._longEdge;

  /// Bounds the frame to a [width] by [height] box. The frame keeps its
  /// aspect ratio, so one side can come out shorter than the box.
  const factory DuetLiveFrameSize.bounds({
    required int width,
    required int height,
  }) = DuetLiveFrameSize._bounds;

  const DuetLiveFrameSize._longEdge(int this.longEdge)
    : maxWidth = null,
      maxHeight = null,
      assert(longEdge >= 2, 'longEdge must be at least 2');

  const DuetLiveFrameSize._bounds({
    required int width,
    required int height,
  }) : longEdge = null,
       maxWidth = width,
       maxHeight = height,
       assert(width >= 2 && height >= 2, 'width and height must be >= 2');

  /// The long-edge bound, or null for a width and height box.
  final int? longEdge;

  /// The width of the box, or null for a long-edge bound.
  final int? maxWidth;

  /// The height of the box, or null for a long-edge bound.
  final int? maxHeight;

  @override
  List<Object?> get props => [longEdge, maxWidth, maxHeight];
}
