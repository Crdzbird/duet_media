import 'dart:async';

import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media/src/widgets/preview_source.dart';
import 'package:duet_media/src/widgets/zoom_sender.dart';
import 'package:flutter/widgets.dart';

/// Turns the pinch and double-tap gestures of a preview into zoom levels.
final class PreviewZoom {
  /// Creates the zoom gestures of [preview].
  factory PreviewZoom({required State<DuetCameraPreview> preview}) =
      PreviewZoom._;

  PreviewZoom._({required this.preview})
    : _sender = ZoomSender(preview: preview);

  /// The state of the preview being zoomed.
  final State<DuetCameraPreview> preview;

  final ZoomSender _sender;
  double _zoom = 1;
  double _pinchStart = 1;

  DuetCameraPreview get _widget => preview.widget;

  /// The controller's zoom when it tracks this camera, otherwise the last
  /// zoom set here.
  double get _current => _widget.target.trackedZoom ?? _zoom;

  /// Remembers the zoom a pinch starts from.
  void onScaleStart(ScaleStartDetails details) {
    _zoom = _current;
    _pinchStart = _zoom;
  }

  /// Follows a pinch. One-finger pans always report a scale of 1.0 and are
  /// ignored.
  void onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount < 2) return;
    final zoom = _clamp(_pinchStart * details.scale);
    if ((zoom - _zoom).abs() < 0.001) return;
    unawaited(_set(zoom));
  }

  /// Goes back to 1.0, or to the nearest zoom the preview allows.
  Future<void> reset() async {
    final zoom = _clamp(1);
    if (_current != zoom) await _set(zoom);
  }

  Future<void> _set(double zoom) {
    _zoom = zoom;
    _widget.onZoomChanged?.call(zoom);
    return _sender.send(zoom);
  }

  double _clamp(double zoom) => zoom.clamp(_widget.minZoom, _widget.maxZoom);
}
