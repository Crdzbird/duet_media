import 'dart:async';
import 'dart:ui';

import 'package:duet_media/src/tracking/duet_detection_tracker.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectedObject;
import 'package:flutter/material.dart';

/// One box as painted this frame: interpolated rect + resolved style.
@immutable
class DuetPaintedBox {
  /// Creates a painted-box snapshot.
  const DuetPaintedBox({
    required this.trackId,
    required this.object,
    required this.score,
    required this.rect,
    required this.opacity,
    required this.color,
  });

  /// Stable track id backing this box.
  final int trackId;

  /// Detected class.
  final DuetDetectedObject object;

  /// Latest detection score.
  final double score;

  /// Normalized rect, interpolated between the previous and current frame.
  final Rect rect;

  /// Composite opacity (enter/exit fade x score fade).
  final double opacity;

  /// Resolved box color.
  final Color color;
}

class _TrackAnim {
  _TrackAnim({
    required this.from,
    required this.to,
    required this.object,
    required this.score,
    required this.opacityFrom,
    required this.opacityTo,
  });

  Rect from;
  Rect to;
  DuetDetectedObject object;
  double score;
  double opacityFrom;
  double opacityTo;
  bool exiting = false;
}

/// Animated live bounding-box overlay (roadmap F2.6).
///
/// Where `DuetDetectionOverlay` repaints raw boxes as they arrive (boxes
/// pop between analyzed frames), this widget runs a
/// [DuetDetectionTracker] internally and *tweens*: each track's box
/// glides from its previous position to the new one over
/// [animationDuration], new objects fade in, departed objects fade out
/// over [exitFadeDuration], colors are stable per class, and opacity is
/// modulated by detection score. Identity comes from the tracker, so a
/// one-frame model flicker never restarts an animation.
///
/// Place it in `DuetCameraPreview.overlay` (the upright-preview
/// coordinate space) and feed it ONE camera's results:
///
/// ```dart
/// DuetCameraPreview(
///   media: media,
///   textureIds: ids,
///   overlay: DuetAnimatedDetectionOverlay(
///     results: media.analysisStream
///         .where((r) => r.cameraId == backCameraId),
///   ),
/// )
/// ```
class DuetAnimatedDetectionOverlay extends StatefulWidget {
  /// Creates an animated detection overlay.
  const DuetAnimatedDetectionOverlay({
    required this.results,
    this.animationDuration = const Duration(milliseconds: 180),
    this.exitFadeDuration = const Duration(milliseconds: 240),
    this.iouThreshold = 0.3,
    this.maxMisses = 3,
    this.minScore = 0,
    this.showLabels = true,
    this.showTrackIds = false,
    this.colorFor,
    super.key,
  });

  /// Analysis results for one camera (filter by cameraId in dual mode).
  final Stream<DuetAnalysisResult> results;

  /// Tween length for box movement between analyzed frames. Roughly the
  /// analysis cadence gives seamless gliding.
  final Duration animationDuration;

  /// Fade-out length for tracks the tracker has exited.
  final Duration exitFadeDuration;

  /// Passed to the internal [DuetDetectionTracker].
  final double iouThreshold;

  /// Passed to the internal [DuetDetectionTracker].
  final int maxMisses;

  /// Boxes scoring below this are not drawn.
  final double minScore;

  /// Whether to draw a `label score%` chip above each box.
  final bool showLabels;

  /// Whether the chip also shows `#trackId` (debugging overlays).
  final bool showTrackIds;

  /// Overrides the per-class color (default: stable golden-angle hue by
  /// class id).
  final Color Function(DuetDetectedObject object)? colorFor;

  /// Default stable per-class color: golden-angle hue spacing by class id
  /// keeps any two classes visually distinct.
  static Color defaultColorFor(DuetDetectedObject object) {
    final hue = (object.classId.clamp(0, 89) * 137.508) % 360.0;
    return HSVColor.fromAHSV(1, hue, 0.65, 1).toColor();
  }

  @override
  State<DuetAnimatedDetectionOverlay> createState() =>
      DuetAnimatedDetectionOverlayState();
}

/// State exposed for deterministic interpolation tests.
@visibleForTesting
class DuetAnimatedDetectionOverlayState
    extends State<DuetAnimatedDetectionOverlay>
    with SingleTickerProviderStateMixin {
  late final DuetDetectionTracker _tracker;
  late final AnimationController _controller;
  StreamSubscription<DuetAnalysisResult>? _subscription;

  final Map<int, _TrackAnim> _anims = {};

  @override
  void initState() {
    super.initState();
    _tracker = DuetDetectionTracker(
      iouThreshold: widget.iouThreshold,
      maxMisses: widget.maxMisses,
    );
    _controller =
        AnimationController(
            vsync: this,
            duration: widget.animationDuration,
          )
          ..addListener(() => setState(() {}))
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              // Exited tracks have fully faded: drop them.
              setState(
                () => _anims.removeWhere((_, a) => a.exiting),
              );
            }
          });
    _subscription = widget.results
        .where((r) => r.detections != null)
        .listen((r) => _applyFrame(_tracker.update(r.detections!)));
  }

  void _applyFrame(DuetTrackedFrame frame) {
    if (!mounted) return;
    final t = _controller.value;
    // Freeze every animation at its current visual state; that becomes
    // the new tween origin so mid-flight updates never jump.
    for (final a in _anims.values) {
      a
        ..from = Rect.lerp(a.from, a.to, t)!
        ..opacityFrom = lerpDouble(a.opacityFrom, a.opacityTo, t)!;
    }

    final seen = <int>{};
    for (final td in frame.tracked) {
      seen.add(td.trackId);
      final rect = td.box.toRect;
      final existing = _anims[td.trackId];
      if (existing == null) {
        // New track: fade in at its rect.
        _anims[td.trackId] = _TrackAnim(
          from: rect,
          to: rect,
          object: td.box.object,
          score: td.box.score,
          opacityFrom: 0,
          opacityTo: 1,
        );
      } else {
        existing
          ..to = rect
          ..score = td.box.score
          ..opacityTo = 1
          ..exiting = false;
      }
    }

    // Tracker-declared exits fade out from wherever they visually are.
    for (final e in frame.events.whereType<DuetObjectExited>()) {
      final a = _anims[e.trackId];
      if (a != null) {
        a
          ..exiting = true
          ..opacityTo = 0
          ..to = a.from;
      }
    }

    // Exit fade may want its own pace: scale the controller duration for
    // this run when only exits changed; movement dominates otherwise.
    final onlyExits =
        frame.tracked.isEmpty && _anims.values.any((a) => a.exiting);
    _controller.duration = onlyExits
        ? widget.exitFadeDuration
        : widget.animationDuration;
    unawaited(_controller.forward(from: 0));
    // Coasting tracks (not seen, not exited) simply hold their state.
    assert(
      seen.length <= _anims.length,
      'every tracked id has an animation entry',
    );
  }

  /// The boxes as they would paint right now (interpolated). Test hook
  /// and the painter's single source of truth.
  @visibleForTesting
  List<DuetPaintedBox> paintedBoxes() {
    final t = _controller.value;
    final resolve =
        widget.colorFor ?? DuetAnimatedDetectionOverlay.defaultColorFor;
    final out = <DuetPaintedBox>[];
    for (final entry in _anims.entries) {
      final a = entry.value;
      if (a.score < widget.minScore) continue;
      final opacity = lerpDouble(
        a.opacityFrom,
        a.opacityTo,
        t,
      )!.clamp(0.0, 1.0);
      if (opacity <= 0.01) continue;
      // Score fade: low-confidence boxes render translucent.
      final scoreOpacity = (0.35 + 0.65 * a.score).clamp(0.0, 1.0);
      out.add(
        DuetPaintedBox(
          trackId: entry.key,
          object: a.object,
          score: a.score,
          rect: Rect.lerp(a.from, a.to, t)!,
          opacity: opacity * scoreOpacity,
          color: resolve(a.object),
        ),
      );
    }
    return out;
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _AnimatedBoxPainter(
          boxes: paintedBoxes(),
          showLabels: widget.showLabels,
          showTrackIds: widget.showTrackIds,
        ),
      ),
    );
  }
}

class _AnimatedBoxPainter extends CustomPainter {
  _AnimatedBoxPainter({
    required this.boxes,
    required this.showLabels,
    required this.showTrackIds,
  });

  final List<DuetPaintedBox> boxes;
  final bool showLabels;
  final bool showTrackIds;

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in boxes) {
      final rect = Rect.fromLTRB(
        b.rect.left * size.width,
        b.rect.top * size.height,
        b.rect.right * size.width,
        b.rect.bottom * size.height,
      );
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = b.color.withValues(alpha: b.opacity);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        stroke,
      );

      if (!showLabels) continue;
      final id = showTrackIds ? ' #${b.trackId}' : '';
      final text = TextPainter(
        text: TextSpan(
          text: '${b.object.label} ${(b.score * 100).round()}%$id',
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
        Paint()..color = b.color.withValues(alpha: 0.85 * b.opacity),
      );
      text.paint(canvas, chip.topLeft + const Offset(pad, pad));
    }
  }

  @override
  bool shouldRepaint(_AnimatedBoxPainter oldDelegate) => true;
}
