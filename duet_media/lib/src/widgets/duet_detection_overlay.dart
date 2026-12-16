import 'package:duet_media/src/widgets/duet_detection_label_builder.dart';
import 'package:duet_media/src/widgets/duet_detection_overlay_state.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult;
import 'package:flutter/widgets.dart';

/// Live bounding-box overlay for on-device detections.
///
/// Give it the plugin's `analysisStream` and use it as
/// `DuetCameraPreview.overlay`. It then sits inside the preview's rotation
/// and mirror, so the boxes line up with the pixels, and the label chips
/// are turned back so they read upright:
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
/// build, so each parent rebuild would cost a new subscription.
///
/// Boxes disappear after [retention] without a fresh result, so a paused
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

  /// Boxes scoring below this are not drawn. The native threshold already
  /// filtered once; this can only tighten it for one overlay.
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
  State<DuetDetectionOverlay> createState() => DuetDetectionOverlayState();
}
