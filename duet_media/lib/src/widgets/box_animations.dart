import 'package:duet_media/src/tracking/duet_detection_tracker.dart';
import 'package:duet_media/src/widgets/box_animation.dart';
import 'package:duet_media/src/widgets/duet_painted_box.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectedObject;
import 'package:flutter/widgets.dart';

/// The animated boxes of one overlay, by track id, and the clock that
/// moves them.
final class BoxAnimations {
  /// Creates an empty set of boxes whose clock ticks with [vsync].
  factory BoxAnimations({required TickerProvider vsync}) = BoxAnimations._;

  BoxAnimations._({required TickerProvider vsync})
    : _clock = AnimationController(vsync: vsync) {
    _clock.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      _boxes.removeWhere((_, box) => box.isExiting);
    });
  }

  final AnimationController _clock;
  final Map<int, BoxAnimation> _boxes = {};

  /// Ticks while boxes move or fade.
  Listenable get ticks => _clock;

  /// Drops every box.
  void clear() => _boxes.clear();

  /// Stops the clock for good.
  void dispose() => _clock.dispose();

  /// Animates from what is on screen now to [frame], over [moveDuration],
  /// or over [exitDuration] when boxes only fade out.
  ///
  /// When nothing moves, the boxes still paint once, for a new score.
  void animateTo(
    DuetTrackedFrame frame, {
    required Duration moveDuration,
    required Duration exitDuration,
  }) {
    if (frame.tracked.isEmpty && _boxes.isEmpty) return;
    _retarget(frame);
    final onlyExits =
        frame.tracked.isEmpty && _boxes.values.any((box) => box.isExiting);
    _clock.duration = onlyExits ? exitDuration : moveDuration;
    if (!_boxes.values.any((box) => box.isMoving)) {
      _clock.value = 1;
      return;
    }
    _clock.forward(from: 0);
  }

  /// Tracks that [frame] neither lists nor reports as exited hold still.
  void _retarget(DuetTrackedFrame frame) {
    for (final box in _boxes.values) {
      box.restartFrom(_clock.value);
    }
    for (final detection in frame.tracked) {
      _boxes.update(
        detection.trackId,
        (box) => box..moveTo(detection.box),
        ifAbsent: () => BoxAnimation(detection.box),
      );
    }
    for (final event in frame.events.whereType<DuetObjectExited>()) {
      _boxes[event.trackId]?.exit();
    }
  }

  /// The boxes as they look right now.
  List<DuetPaintedBox> painted({
    required double minScore,
    required Color Function(DuetDetectedObject object) colorFor,
  }) => [
    for (final MapEntry(key: trackId, value: box) in _boxes.entries)
      ?box.paintedAt(
        _clock.value,
        trackId: trackId,
        minScore: minScore,
        colorFor: colorFor,
      ),
  ];
}
