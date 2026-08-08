import 'dart:async';

import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectionBox;
import 'package:flutter/material.dart';

/// Live bounding-box overlay for on-device detections.
///
/// Feed it the plugin's `analysisStream` (filtered to one camera in dual
/// mode) and stack it over the matching preview — most conveniently as
/// `DuetCameraPreview.overlay`, which places it inside the preview's
/// rotation/mirror transform so the normalized sensor-space boxes line up
/// with the pixels without any coordinate math here:
///
/// ```dart
/// DuetCameraPreview(
///   media: media,
///   textureIds: ids,
///   overlay: DuetDetectionOverlay(
///     results: media.analysisStream
///         .where((r) => r.cameraId == backCameraId),
///   ),
/// )
/// ```
///
/// Boxes fade out after [retention] without a fresh result, so a paused
/// analyzer never leaves stale boxes on screen.
class DuetDetectionOverlay extends StatefulWidget {
  /// Creates a detection overlay driven by [results].
  const DuetDetectionOverlay({
    required this.results,
    this.minScore = 0,
    this.color = const Color(0xFF64FFDA),
    this.showLabels = true,
    this.retention = const Duration(milliseconds: 1500),
    super.key,
  });

  /// Analysis results to render (already filtered to this preview's camera
  /// when running dual analysis).
  final Stream<DuetAnalysisResult> results;

  /// Boxes scoring below this are not drawn (the native threshold already
  /// filtered once; this is a per-overlay tightening knob).
  final double minScore;

  /// Box and label color.
  final Color color;

  /// Whether to draw a `label score%` chip above each box.
  final bool showLabels;

  /// How long the last boxes stay visible without a fresh result.
  final Duration retention;

  @override
  State<DuetDetectionOverlay> createState() => _DuetDetectionOverlayState();
}

class _DuetDetectionOverlayState extends State<DuetDetectionOverlay> {
  List<DuetDetectionBox> _boxes = const [];
  Stream<DuetAnalysisResult>? _subscribed;
  StreamSubscription<DuetAnalysisResult>? _subscription;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(DuetDetectionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.results, _subscribed)) {
      unawaited(_subscription?.cancel());
      _subscribe();
    }
  }

  void _subscribe() {
    _subscribed = widget.results;
    _subscription = widget.results.listen(_onResult);
  }

  void _onResult(DuetAnalysisResult result) {
    if (!mounted) return;
    final boxes = result.detections;
    if (boxes == null) return; // detector inactive: keep whatever is shown
    final generation = ++_generation;
    setState(() => _boxes = boxes);
    if (boxes.isNotEmpty) {
      // Clear stale boxes if no newer result arrives within the retention
      // window (analyzer stopped, camera covered, detection lost).
      Future<void>.delayed(widget.retention, () {
        if (mounted && _generation == generation) {
          setState(() => _boxes = const []);
        }
      });
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _DetectionBoxPainter(
          boxes: _boxes,
          minScore: widget.minScore,
          color: widget.color,
          showLabels: widget.showLabels,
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
  });

  final List<DuetDetectionBox> boxes;
  final double minScore;
  final Color color;
  final bool showLabels;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color;
    final fill = Paint()..color = color.withValues(alpha: 0.85);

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
      final label = '${box.object.label} ${(box.score * 100).round()}%';
      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Colors.black,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      const pad = 4.0;
      final chipTop = (rect.top - text.height - 2 * pad).clamp(
        0.0,
        size.height - text.height - 2 * pad,
      );
      final chip = Rect.fromLTWH(
        rect.left.clamp(0.0, size.width - text.width - 2 * pad),
        chipTop,
        text.width + 2 * pad,
        text.height + 2 * pad,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(chip, const Radius.circular(4)),
        fill,
      );
      text.paint(canvas, chip.topLeft + const Offset(pad, pad));
    }
  }

  @override
  bool shouldRepaint(_DetectionBoxPainter oldDelegate) =>
      oldDelegate.boxes != boxes ||
      oldDelegate.minScore != minScore ||
      oldDelegate.color != color ||
      oldDelegate.showLabels != showLabels;
}
