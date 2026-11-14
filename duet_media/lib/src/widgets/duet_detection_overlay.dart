import 'dart:async';

import 'package:duet_media/src/widgets/detection_label.dart';
import 'package:duet_media/src/widgets/duet_detection_label_builder.dart';
import 'package:duet_media/src/widgets/duet_preview_orientation.dart';
import 'package:duet_media/src/widgets/upright_frame.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectionBox;
import 'package:flutter/material.dart';

/// Live bounding-box overlay for on-device detections.
///
/// Feed it the plugin's `analysisStream` and stack it over the matching
/// preview, most conveniently as `DuetCameraPreview.overlay`. That places
/// it inside the preview's rotation and mirror, so the normalized
/// sensor-space boxes line up with the pixels without any coordinate math
/// here, and the label chips are counter-rotated so they still read
/// upright:
///
/// ```dart
/// DuetCameraPreview(
///   media: media,
///   textureIds: ids,
///   overlay: DuetDetectionOverlay(
///     results: media.analysisStream,
///     cameraId: backCameraId,
///   ),
/// )
/// ```
///
/// Pass the stream itself and select the camera with [cameraId]. A stream
/// built inline (`analysisStream.where(...)`) is a new object on every
/// build, which forces a cancel and a new subscription each time the
/// parent rebuilds.
///
/// Boxes fade out after [retention] without a fresh result, so a paused
/// analyzer never leaves stale boxes on screen.
class DuetDetectionOverlay extends StatefulWidget {
  /// Creates a detection overlay driven by [results].
  const DuetDetectionOverlay({
    required this.results,
    this.cameraId,
    this.minScore = 0,
    this.color = const Color(0xFF64FFDA),
    this.showLabels = true,
    this.labelBuilder = defaultDetectionLabel,
    this.retention = const Duration(milliseconds: 1500),
    super.key,
  });

  /// Analysis results to render.
  final Stream<DuetAnalysisResult> results;

  /// When set, only results from this camera are drawn. Use it in dual
  /// mode instead of filtering [results] inline.
  final String? cameraId;

  /// Boxes scoring below this are not drawn (the native threshold already
  /// filtered once; this is a per-overlay tightening knob).
  final double minScore;

  /// Box and label color.
  final Color color;

  /// Whether to draw a `label score%` chip above each box.
  final bool showLabels;

  /// Builds each chip's text. Replace it to localize category names.
  final DuetDetectionLabelBuilder labelBuilder;

  /// How long the last boxes stay visible without a fresh result.
  final Duration retention;

  @override
  State<DuetDetectionOverlay> createState() => _DuetDetectionOverlayState();
}

class _DuetDetectionOverlayState extends State<DuetDetectionOverlay> {
  List<DuetDetectionBox> _boxes = const [];
  StreamSubscription<DuetAnalysisResult>? _subscription;
  Timer? _retention;

  @override
  void initState() {
    super.initState();
    _subscription = widget.results.listen(_onResult);
  }

  /// Subscribes to the new stream before cancelling the old one, so a
  /// shared upstream never sees its listener count drop to zero.
  @override
  void didUpdateWidget(DuetDetectionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cameraId != oldWidget.cameraId) _clear();
    if (widget.results == oldWidget.results) return;
    final previous = _subscription;
    _subscription = widget.results.listen(_onResult);
    unawaited(previous?.cancel());
  }

  void _clear() {
    _retention?.cancel();
    _boxes = const [];
  }

  /// Results without a detection list mean the detector is inactive, so
  /// whatever is shown stays until [DuetDetectionOverlay.retention] ends.
  void _onResult(DuetAnalysisResult result) {
    if (!mounted) return;
    final cameraId = widget.cameraId;
    if (cameraId != null && result.cameraId != cameraId) return;
    final boxes = result.detections;
    if (boxes == null) return;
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
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orientation = DuetPreviewOrientation.maybeOf(context);
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _DetectionBoxPainter(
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

class _DetectionBoxPainter extends CustomPainter {
  _DetectionBoxPainter({
    required this.boxes,
    required this.minScore,
    required this.color,
    required this.showLabels,
    required this.labelBuilder,
    required this.quarterTurns,
    required this.mirrored,
  });

  final List<DuetDetectionBox> boxes;
  final double minScore;
  final Color color;
  final bool showLabels;
  final DuetDetectionLabelBuilder labelBuilder;
  final int quarterTurns;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color;
    final frame = UprightFrame(
      textureSize: size,
      quarterTurns: quarterTurns,
      mirrored: mirrored,
    );

    for (final box in boxes) {
      if (box.score < minScore) continue;
      final rect = Rect.fromLTRB(
        box.xmin * size.width,
        box.ymin * size.height,
        box.xmax * size.width,
        box.ymax * size.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        stroke,
      );

      if (!showLabels) continue;
      DetectionLabel(
        text: labelBuilder(box.object, box.score),
        color: color.withValues(alpha: 0.85),
      ).paint(canvas, rect, frame);
    }
  }

  @override
  bool shouldRepaint(_DetectionBoxPainter oldDelegate) =>
      oldDelegate.boxes != boxes ||
      oldDelegate.minScore != minScore ||
      oldDelegate.color != color ||
      oldDelegate.showLabels != showLabels ||
      oldDelegate.labelBuilder != labelBuilder ||
      oldDelegate.quarterTurns != quarterTurns ||
      oldDelegate.mirrored != mirrored;
}
