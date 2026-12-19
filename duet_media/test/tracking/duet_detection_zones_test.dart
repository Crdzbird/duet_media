// Sequential update calls read as frames, not as a cascade.
// ignore_for_file: cascade_invocations

import 'dart:ui';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

DuetDetectionBox box(
  double x,
  double y, {
  double size = 0.2,
  DuetDetectedObject object = DuetDetectedObject.person,
}) => DuetDetectionBox(
  object: object,
  score: 0.9,
  xmin: x,
  ymin: y,
  xmax: x + size,
  ymax: y + size,
);

DuetTrackedFrame frame(
  List<DuetTrackedDetection> tracked, {
  List<DuetTrackEvent> events = const [],
}) => DuetTrackedFrame(tracked: tracked, events: events);

DuetTrackedDetection td(int id, DuetDetectionBox b) =>
    DuetTrackedDetection(box: b, trackId: id);

void main() {
  final lowerHalf = DuetDetectionZone.rect(
    name: 'lower',
    rect: const Rect.fromLTRB(0, 0.5, 1, 1),
  );

  group('DuetDetectionZone', () {
    test('rect containment via bottom-center anchor', () {
      expect(lowerHalf.containsBox(box(0.4, 0.4)), isTrue);
      expect(lowerHalf.containsBox(box(0.4, 0.1)), isFalse);
      expect(
        lowerHalf.containsBox(box(0.4, 0.4), anchor: DuetZoneAnchor.center),
        isTrue,
      );
    });

    test('concave polygon containment', () {
      final u = DuetDetectionZone(
        name: 'u',
        polygon: const [
          Offset(0.2, 0.2),
          Offset(0.4, 0.2),
          Offset(0.4, 0.6),
          Offset(0.6, 0.6),
          Offset(0.6, 0.2),
          Offset(0.8, 0.2),
          Offset(0.8, 0.8),
          Offset(0.2, 0.8),
        ],
      );
      expect(u.contains(const Offset(0.3, 0.5)), isTrue);
      expect(u.contains(const Offset(0.5, 0.3)), isFalse);
      expect(u.contains(const Offset(0.5, 0.7)), isTrue);
      expect(u.contains(const Offset(0.1, 0.5)), isFalse);
    });
  });

  group('DuetZoneMonitor', () {
    test('enter and exit fire on crossings with stable ids', () {
      final monitor = DuetZoneMonitor(zones: [lowerHalf]);

      var f = monitor.update(frame([td(7, box(0.4, 0.1))]));
      expect(f.events, isEmpty);
      expect(f.occupancy['lower'], isEmpty);

      f = monitor.update(frame([td(7, box(0.4, 0.5))]));
      final entered = f.events.whereType<DuetZoneEntered>().single;
      expect(entered.trackId, 7);
      expect(entered.zone.name, 'lower');
      expect(f.occupancy['lower']!.single.trackId, 7);

      f = monitor.update(frame([td(7, box(0.45, 0.55))]));
      expect(f.events, isEmpty);

      f = monitor.update(frame([td(7, box(0.4, 0.1))]));
      final exited = f.events.whereType<DuetZoneExited>().single;
      expect(exited.trackId, 7);
    });

    test('leaving the frame exits the zone via the tracker event', () {
      final monitor = DuetZoneMonitor(zones: [lowerHalf]);
      monitor.update(frame([td(3, box(0.4, 0.6))]));

      var f = monitor.update(frame([]));
      expect(f.events, isEmpty);

      f = monitor.update(
        frame(
          [],
          events: [DuetZoneExitTestHelper.objectExited(3, box(0.4, 0.6))],
        ),
      );
      expect(f.events.whereType<DuetZoneExited>().single.trackId, 3);
    });

    test('multiple zones report independently', () {
      final upper = DuetDetectionZone.rect(
        name: 'upper',
        rect: const Rect.fromLTRB(0, 0, 1, 0.5),
      );
      final monitor = DuetZoneMonitor(
        zones: [lowerHalf, upper],
        anchor: DuetZoneAnchor.center,
      );
      final f = monitor.update(
        frame([td(1, box(0.1, 0.1)), td(2, box(0.5, 0.7))]),
      );
      expect(f.occupancy['upper']!.single.trackId, 1);
      expect(f.occupancy['lower']!.single.trackId, 2);
      expect(f.events.whereType<DuetZoneEntered>(), hasLength(2));
    });

    test('end-to-end with a real tracker', () async {
      final tracker = DuetDetectionTracker();
      final monitor = DuetZoneMonitor(zones: [lowerHalf]);
      final source = Stream<DuetAnalysisResult>.fromIterable([
        DuetAnalysisResult(
          motionDetected: true,
          changePercentage: 0.2,
          humanDetected: false,
          humanConfidence: 0,
          detections: [box(0.4, 0.25)],
        ),
        DuetAnalysisResult(
          motionDetected: true,
          changePercentage: 0.2,
          humanDetected: false,
          humanConfidence: 0,
          detections: [box(0.4, 0.35)],
        ),
      ]);

      final frames = await monitor.bind(tracker.bind(source)).toList();
      expect(frames.first.events, isEmpty);
      expect(frames.last.events.whereType<DuetZoneEntered>().single.trackId, 1);
    });
  });

  group('a rotated or mirrored preview', () {
    final feet = box(0.75, 0.4);

    List<String> occupied(DuetZoneMonitor monitor) => [
      for (final entry
          in monitor.update(frame([td(1, feet)])).occupancy.entries)
        if (entry.value.isNotEmpty) entry.key,
    ];

    test('a box at the right of the sensor is at the bottom when upright', () {
      expect(occupied(DuetZoneMonitor(zones: [lowerHalf])), ['lower']);
      final upright = DuetZoneMonitor(
        rotationDegrees: 90,
        zones: [
          DuetDetectionZone.rect(
            name: 'bottom edge',
            rect: const Rect.fromLTRB(0, 0.9, 1, 1),
          ),
        ],
      );
      expect(occupied(upright), ['bottom edge']);
    });

    test('mirroring swaps left and right', () {
      DuetZoneMonitor left({required bool mirrored}) => DuetZoneMonitor(
        mirrored: mirrored,
        zones: [
          DuetDetectionZone.rect(
            name: 'left',
            rect: const Rect.fromLTRB(0, 0, 0.5, 1),
          ),
        ],
      );
      expect(occupied(left(mirrored: false)), isEmpty);
      expect(occupied(left(mirrored: true)), ['left']);
    });

    test('the rotation can change while the monitor runs', () {
      final monitor = DuetZoneMonitor(
        zones: [
          DuetDetectionZone.rect(
            name: 'bottom edge',
            rect: const Rect.fromLTRB(0, 0.9, 1, 1),
          ),
        ],
      );
      expect(occupied(monitor), isEmpty);
      monitor.rotationDegrees = 90;
      expect(occupied(monitor), ['bottom edge']);
    });
  });
}

/// Builds tracker exit events for tests without exposing internals.
extension DuetZoneExitTestHelper on Never {
  static DuetObjectExited objectExited(int id, DuetDetectionBox last) =>
      DuetObjectExited(trackId: id, object: last.object, lastBox: last);
}
