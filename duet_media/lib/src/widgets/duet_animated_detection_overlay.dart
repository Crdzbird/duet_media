import 'dart:async';
import 'dart:ui';

import 'package:duet_media/src/tracking/duet_detection_tracker.dart';
import 'package:duet_media/src/widgets/detection_label.dart';
import 'package:duet_media/src/widgets/duet_detection_label_builder.dart';
import 'package:duet_media/src/widgets/duet_preview_orientation.dart';
import 'package:duet_media/src/widgets/upright_frame.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectedObject;
import 'package:flutter/widgets.dart';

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

  bool get isMoving => from != to || opacityFrom != opacityTo;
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
/// Place it in `DuetCameraPreview.overlay` and select ONE camera with
/// [cameraId]:
///
/// ```dart
/// DuetCameraPreview(
///   media: media,
///   textureIds: ids,
///   overlay: DuetAnimatedDetectionOverlay(
///     results: media.analysisStream,
///     cameraId: backCameraId,
///   ),
/// )
/// ```
///
/// Pass the stream itself rather than one filtered inline: a stream built
/// in `build` is a new object every time, which costs a new subscription
/// on each parent rebuild. Changing [cameraId] restarts tracking, because
/// identity does not carry across lenses. Boxes are painted in texture
/// space; label chips are counter-rotated so they read upright inside the
/// preview.
class DuetAnimatedDetectionOverlay extends StatefulWidget {
  /// Creates an animated detection overlay.
  const DuetAnimatedDetectionOverlay({
    required this.results,
    this.cameraId,
    this.animationDuration = const Duration(milliseconds: 180),
    this.exitFadeDuration = const Duration(milliseconds: 240),
    this.iouThreshold = 0.3,
    this.maxMisses = 3,
    this.minScore = 0,
    this.showLabels = true,
    this.labelBuilder = defaultDetectionLabel,
    this.showTrackIds = false,
    this.colorFor,
    super.key,
  });

  /// Analysis results to track and render.
  final Stream<DuetAnalysisResult> results;

  /// When set, only results from this camera are tracked. Use it in dual
  /// mode instead of filtering [results] inline.
  final String? cameraId;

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

  /// Builds each chip's text. Replace it to localize category names.
  final DuetDetectionLabelBuilder labelBuilder;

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
        AnimationController(vsync: this, duration: widget.animationDuration)
          ..addStatusListener((status) {
            if (status != AnimationStatus.completed) return;
            // Exited tracks have fully faded: drop them.
            _anims.removeWhere((_, a) => a.exiting);
          });
    _subscription = widget.results.listen(_onResult);
  }

  /// A different camera restarts tracking, because identity is
  /// meaningless across lenses. A different stream only moves the
  /// subscription (new one first, so a shared upstream never drops to
  /// zero listeners) and keeps the tracks, so a stream rebuilt by the
  /// parent on every build does not make boxes flicker.
  @override
  void didUpdateWidget(DuetAnimatedDetectionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cameraId != oldWidget.cameraId) {
      _tracker.reset();
      _anims.clear();
    }
    if (widget.results == oldWidget.results) return;
    final previous = _subscription;
    _subscription = widget.results.listen(_onResult);
    unawaited(previous?.cancel());
  }

  void _onResult(DuetAnalysisResult result) {
    final cameraId = widget.cameraId;
    if (cameraId != null && result.cameraId != cameraId) return;
    final detections = result.detections;
    if (detections == null) return;
    _applyFrame(_tracker.update(detections));
  }

  void _applyFrame(DuetTrackedFrame frame) {
    if (!mounted) return;
    if (frame.tracked.isEmpty && _anims.isEmpty) return;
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
    if (_anims.values.any((a) => a.isMoving)) {
      _controller.forward(from: 0);
    } else {
      // Nothing to animate: paint once, for a new score or class.
      _controller.value = 1;
    }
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
    final orientation = DuetPreviewOrientation.maybeOf(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _AnimatedBoxPainter(
            animation: _controller,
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

class _AnimatedBoxPainter extends CustomPainter {
  _AnimatedBoxPainter({
    required Listenable animation,
    required this.boxes,
    required this.showLabels,
    required this.labelBuilder,
    required this.showTrackIds,
    required this.quarterTurns,
    required this.mirrored,
  }) : super(repaint: animation);

  /// Read on every paint, so a frame of the animation costs no widget build.
  final List<DuetPaintedBox> Function() boxes;
  final bool showLabels;
  final DuetDetectionLabelBuilder labelBuilder;
  final bool showTrackIds;
  final int quarterTurns;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = UprightFrame(
      textureSize: size,
      quarterTurns: quarterTurns,
      mirrored: mirrored,
    );
    for (final b in boxes()) {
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
      DetectionLabel(
        text: '${labelBuilder(b.object, b.score)}$id',
        color: b.color.withValues(alpha: 0.85 * b.opacity),
      ).paint(canvas, rect, frame);
    }
  }

  @override
  bool shouldRepaint(_AnimatedBoxPainter oldDelegate) => true;
}
