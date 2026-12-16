import 'dart:async';

import 'package:duet_media/src/widgets/detection_box_painter.dart';
import 'package:duet_media/src/widgets/detection_feed.dart';
import 'package:duet_media/src/widgets/duet_detection_overlay.dart';
import 'package:duet_media/src/widgets/duet_preview_orientation.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;
import 'package:flutter/widgets.dart';

/// Keeps the latest boxes of a [DuetDetectionOverlay] until they expire.
final class DuetDetectionOverlayState extends State<DuetDetectionOverlay> {
  List<DuetDetectionBox> _boxes = const [];
  late final DetectionFeed _feed;
  Timer? _retention;

  @override
  void initState() {
    super.initState();
    _feed = DetectionFeed(
      cameraId: () => widget.cameraId,
      onDetections: _onDetections,
    )..follow(widget.results);
  }

  @override
  void didUpdateWidget(DuetDetectionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cameraId != oldWidget.cameraId) _clear();
    if (widget.results != oldWidget.results) _feed.follow(widget.results);
  }

  void _clear() {
    _retention?.cancel();
    _boxes = const [];
  }

  void _onDetections(List<DuetDetectionBox> boxes) {
    if (!mounted) return;
    _retention?.cancel();
    setState(() => _boxes = boxes);
    if (boxes.isEmpty) return;
    _retention = Timer(widget.retention, () {
      if (mounted) setState(() => _boxes = const []);
    });
  }

  @override
  void dispose() {
    _retention?.cancel();
    _feed.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orientation = DuetPreviewOrientation.maybeOf(context);
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: DetectionBoxPainter(
          boxes: _boxes,
          minScore: widget.minScore,
          color: widget.color,
          showLabels: widget.showLabels,
          labelBuilder: widget.labelBuilder,
          quarterTurns: orientation?.quarterTurns ?? 0,
          mirrored: orientation?.mirrored ?? false,
        ),
      ),
    );
  }
}
