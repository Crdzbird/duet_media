import 'dart:ui';

import 'package:duet_media/src/widgets/duet_painted_box.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectedObject, DuetDetectionBox;

/// The movement and fade of one tracked box. Progress `t` runs from 0 to 1
/// over one animation run.
final class BoxAnimation {
  /// Starts a fade-in at the rect of [box].
  factory BoxAnimation(DuetDetectionBox box) = BoxAnimation._;

  BoxAnimation._(DuetDetectionBox box)
    : _from = box.toRect,
      _to = box.toRect,
      _object = box.object,
      _score = box.score;

  final DuetDetectedObject _object;
  double _score;
  Rect _from;
  Rect _to;
  double _opacityFrom = 0;
  double _opacityTo = 1;
  bool _isExiting = false;

  /// Whether the box is fading out because its track ended.
  bool get isExiting => _isExiting;

  /// Whether the next run changes anything on screen.
  bool get isMoving => _from != _to || _opacityFrom != _opacityTo;

  /// Makes the state shown at [t] the start of the next run, so an update
  /// in the middle of a run never makes the box jump.
  void restartFrom(double t) {
    _from = _rectAt(t);
    _opacityFrom = _opacityAt(t);
  }

  /// Heads for the new position and score of [box].
  void moveTo(DuetDetectionBox box) {
    _to = box.toRect;
    _score = box.score;
    _opacityTo = 1;
    _isExiting = false;
  }

  /// Fades out in place.
  void exit() {
    _isExiting = true;
    _opacityTo = 0;
    _to = _from;
  }

  /// The box as it looks at [t], or null when it is too faint or scores
  /// below [minScore]. A low score makes the box more transparent.
  DuetPaintedBox? paintedAt(
    double t, {
    required int trackId,
    required double minScore,
    required Color Function(DuetDetectedObject object) colorFor,
  }) {
    if (_score < minScore) return null;
    final opacity = _opacityAt(t).clamp(0.0, 1.0);
    if (opacity <= 0.01) return null;
    final scoreOpacity = (0.35 + 0.65 * _score).clamp(0.0, 1.0);
    return DuetPaintedBox(
      trackId: trackId,
      object: _object,
      score: _score,
      rect: _rectAt(t),
      opacity: opacity * scoreOpacity,
      color: colorFor(_object),
    );
  }

  Rect _rectAt(double t) => Rect.lerp(_from, _to, t)!;

  double _opacityAt(double t) => lerpDouble(_opacityFrom, _opacityTo, t)!;
}
