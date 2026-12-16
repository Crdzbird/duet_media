import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media/src/widgets/preview_source.dart';
import 'package:flutter/widgets.dart';

/// Sends zoom levels to the camera of a preview, one call at a time.
///
/// A level that arrives during a call replaces the one that is waiting, so
/// a fast pinch never builds up a queue of old levels.
final class ZoomSender {
  /// Creates a sender for the preview that [preview] currently shows. It
  /// stops when that state is unmounted.
  factory ZoomSender({required State<DuetCameraPreview> preview}) =
      ZoomSender._;

  ZoomSender._({required this.preview});

  /// The state of the preview being zoomed.
  final State<DuetCameraPreview> preview;

  bool _isSending = false;
  double? _waiting;

  /// Sends [zoom], now or after the call in flight.
  Future<void> send(double zoom) async {
    _waiting = zoom;
    if (_isSending) return;
    _isSending = true;
    while (preview.mounted && _waiting != null) {
      final next = _waiting!;
      _waiting = null;
      await _trySend(next);
    }
    _isSending = false;
  }

  /// Zoom is cosmetic: a rejected call must not break the gesture.
  Future<void> _trySend(double zoom) async {
    try {
      await preview.widget.target.setZoom(zoom);
    } on Exception catch (_) {}
  }
}
