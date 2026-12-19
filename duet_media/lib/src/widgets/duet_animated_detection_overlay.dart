import 'package:duet_media/src/widgets/duet_animated_detection_overlay_state.dart';
import 'package:duet_media/src/widgets/duet_detection_label_builder.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult, DuetDetectedObject;
import 'package:flutter/widgets.dart';

export 'duet_animated_detection_overlay_state.dart';
export 'duet_painted_box.dart';

/// Bounding-box overlay that moves smoothly between analyzed frames.
///
/// Where `DuetDetectionOverlay` repaints raw boxes as they arrive, this
/// widget tracks them: each box glides to its new position over
/// [animationDuration], new objects fade in, and departed ones fade out
/// over [exitFadeDuration]. A lower score makes a box more transparent.
///
/// Use it as `DuetCameraPreview.overlay` and select ONE camera with
/// [cameraId]:
///
/// ```dart
/// DuetAnimatedDetectionOverlay(
///   results: media.analysisStream,
///   cameraId: backCameraId,
/// )
/// ```
///
/// Pass the stream itself rather than one filtered inline, which would be
/// a new object, and a new subscription, on each parent rebuild. Changing
/// [cameraId] restarts tracking.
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

  /// How long a box takes to reach its new position. A value close to the
  /// time between analyzed frames looks smoothest.
  final Duration animationDuration;

  /// Fade-out length for tracks the tracker has exited.
  final Duration exitFadeDuration;

  /// See `DuetDetectionTracker.iouThreshold`.
  final double iouThreshold;

  /// See `DuetDetectionTracker.maxMisses`.
  final int maxMisses;

  /// Boxes scoring below this are not drawn.
  final double minScore;

  /// Whether to draw a `label score%` chip above each box.
  final bool showLabels;

  /// Builds each chip's text. Replace it to localize category names.
  final DuetDetectionLabelBuilder labelBuilder;

  /// Whether the chip also shows `#trackId` (debugging overlays).
  final bool showTrackIds;

  /// Overrides the per-class color; defaults to [defaultColorFor].
  final Color Function(DuetDetectedObject object)? colorFor;

  /// A stable color per class. Hues are spaced by the golden angle, which
  /// keeps classes easy to tell apart.
  static Color defaultColorFor(DuetDetectedObject object) {
    final hue = (object.classId.clamp(0, 89) * 137.508) % 360.0;
    return HSVColor.fromAHSV(1, hue, 0.65, 1).toColor();
  }

  @override
  State<DuetAnimatedDetectionOverlay> createState() =>
      DuetAnimatedDetectionOverlayState();
}
