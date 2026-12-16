import 'package:duet_media/src/tracking/duet_detection_tracker.dart';
import 'package:duet_media/src/widgets/animated_box_painter.dart';
import 'package:duet_media/src/widgets/box_animations.dart';
import 'package:duet_media/src/widgets/detection_feed.dart';
import 'package:duet_media/src/widgets/duet_animated_detection_overlay.dart';
import 'package:duet_media/src/widgets/duet_preview_orientation.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;
import 'package:flutter/widgets.dart';

/// Tracks the results of a [DuetAnimatedDetectionOverlay] and animates
/// their boxes. Visible so tests can read [paintedBoxes].
@visibleForTesting
class DuetAnimatedDetectionOverlayState
    extends State<DuetAnimatedDetectionOverlay>
    with SingleTickerProviderStateMixin {
  late DuetDetectionTracker _tracker;
  late final BoxAnimations _boxes;
  late final DetectionFeed _feed;

  @override
  void initState() {
    super.initState();
    _tracker = _newTracker();
    _boxes = BoxAnimations(vsync: this);
    _feed = DetectionFeed(
      cameraId: () => widget.cameraId,
      onDetections: _onDetections,
    )..follow(widget.results);
  }

  DuetDetectionTracker _newTracker() => DuetDetectionTracker(
    iouThreshold: widget.iouThreshold,
    maxMisses: widget.maxMisses,
  );

  /// New tracking settings or a new camera restart the tracking.
  /// A new stream keeps the tracks, so boxes do not flicker.
  @override
  void didUpdateWidget(DuetAnimatedDetectionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cameraId != oldWidget.cameraId ||
        widget.iouThreshold != oldWidget.iouThreshold ||
        widget.maxMisses != oldWidget.maxMisses) {
      _tracker = _newTracker();
      _boxes.clear();
    }
    if (widget.results != oldWidget.results) _feed.follow(widget.results);
  }

  void _onDetections(List<DuetDetectionBox> detections) {
    final frame = _tracker.update(detections);
    if (!mounted) return;
    _boxes.animateTo(
      frame,
      moveDuration: widget.animationDuration,
      exitDuration: widget.exitFadeDuration,
    );
  }

  /// The boxes as they would paint right now.
  @visibleForTesting
  List<DuetPaintedBox> paintedBoxes() => _boxes.painted(
    minScore: widget.minScore,
    colorFor: widget.colorFor ?? DuetAnimatedDetectionOverlay.defaultColorFor,
  );

  @override
  void dispose() {
    _feed.cancel();
    _boxes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orientation = DuetPreviewOrientation.maybeOf(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: AnimatedBoxPainter(
            animation: _boxes.ticks,
            boxes: paintedBoxes,
            showLabels: widget.showLabels,
            labelBuilder: widget.labelBuilder,
            showTrackIds: widget.showTrackIds,
            quarterTurns: orientation?.quarterTurns ?? 0,
            mirrored: orientation?.mirrored ?? false,
          ),
        ),
      ),
    );
  }
}
