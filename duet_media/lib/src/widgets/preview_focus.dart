import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media/src/widgets/preview_camera_target.dart';
import 'package:duet_media/src/widgets/preview_source.dart';
import 'package:flutter/widgets.dart';

/// Turns the tap and long-press gestures of a preview into focus, exposure
/// and lock calls.
///
/// Failed calls are ignored: an error per tap would only be noise on
/// devices without focus support.
final class PreviewFocus {
  /// Creates the focus gestures of [preview]. [onAim] receives each point
  /// the user picks, before the camera is called.
  factory PreviewFocus({
    required State<DuetCameraPreview> preview,
    required ValueChanged<Offset> onAim,
  }) = PreviewFocus._;

  PreviewFocus._({required this.preview, required this.onAim});

  /// The state of the preview being focused.
  final State<DuetCameraPreview> preview;

  /// Receives each picked point, in the preview's own coordinates.
  final ValueChanged<Offset> onAim;

  bool _isLocked = false;

  /// Whether focus and exposure are locked.
  bool get isLocked => _isLocked;

  /// Focuses on [position] in a preview of [size]. When focus and exposure
  /// are locked they are released first, so one tap is enough to get back
  /// to automatic focus.
  Future<void> focusAt(Offset position, Size size) async {
    if (size.isEmpty) return;
    final target = preview.widget.target;
    final point = _toCameraPoint(position, size);
    onAim(position);
    try {
      if (_isLocked) await _setLocked(target, locked: false);
      await target.setFocusPoint(point);
      if (preview.widget.tapAlsoSetsExposure) {
        await target.setExposurePoint(point);
      }
      _reportFocus(point);
    } on Exception catch (_) {}
  }

  /// Focuses and exposes on [position], then locks both there.
  Future<void> lockAt(Offset position, Size size) async {
    if (size.isEmpty) return;
    final target = preview.widget.target;
    final point = _toCameraPoint(position, size);
    onAim(position);
    try {
      await target.setFocusPoint(point);
      await target.setExposurePoint(point);
      await _setLocked(target, locked: true);
      _reportFocus(point);
    } on Exception catch (_) {}
  }

  /// Releases focus and exposure if they are locked.
  Future<void> unlock() async {
    if (!_isLocked) return;
    try {
      await _setLocked(preview.widget.target, locked: false);
    } on Exception catch (_) {}
  }

  /// Forgets the lock of a camera this preview no longer drives.
  void forgetLock() => _isLocked = false;

  Future<void> _setLocked(
    PreviewCameraTarget target, {
    required bool locked,
  }) async {
    await target.setLocked(locked: locked);
    _isLocked = locked;
    if (preview.mounted) preview.widget.onLockChanged?.call(locked);
  }

  void _reportFocus(Offset point) {
    if (preview.mounted) preview.widget.onFocusPointSet?.call(point);
  }

  /// Converts a position to the normalized upright coordinates the camera
  /// expects, which are never mirrored.
  Offset _toCameraPoint(Offset position, Size size) {
    final x = (position.dx / size.width).clamp(0.0, 1.0);
    final y = (position.dy / size.height).clamp(0.0, 1.0);
    return Offset(preview.widget.mirror ? 1.0 - x : x, y);
  }
}
