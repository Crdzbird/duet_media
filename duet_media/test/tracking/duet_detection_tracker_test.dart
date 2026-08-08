// Sequential tracker.update calls read as frames, not as a cascade.
// ignore_for_file: cascade_invocations

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

DuetDetectionBox box(
  double x,
  double y, {
  double size = 0.2,
  DuetDetectedObject object = DuetDetectedObject.person,
  double score = 0.9,
}) =>
    DuetDetectionBox(
      object: object,
      score: score,
      xmin: x,
      ymin: y,
      xmax: x + size,
      ymax: y + size,
    );

void main() {
  group('DuetDetectionTracker', () {
    test('a moving object keeps its track id', () {
      final tracker = DuetDetectionTracker();
      final f1 = tracker.update([box(0.1, 0.1)]);
      expect(f1.tracked.single.trackId, 1);
      expect(f1.events.single, isA<DuetObjectEntered>());

      // Slide the box a little each frame — IoU stays high.
      final f2 = tracker.update([box(0.13, 0.1)]);
      final f3 = tracker.update([box(0.16, 0.11)]);
      expect(f2.tracked.single.trackId, 1);
      expect(f3.tracked.single.trackId, 1);
      expect(f2.events, isEmpty);
      expect(f3.events, isEmpty);
    });

    test('a distinct new object gets a new id and an entered event', () {
      final tracker = DuetDetectionTracker();
      tracker.update([box(0.1, 0.1)]);
      final f2 = tracker.update([box(0.1, 0.1), box(0.7, 0.7)]);

      expect(f2.tracked, hasLength(2));
      expect(f2.tracked.map((t) => t.trackId), containsAll([1, 2]));
      final entered = f2.events.whereType<DuetObjectEntered>().single;
      expect(entered.detection.trackId, 2);
    });

    test('exit fires only after maxMisses unmatched frames', () {
      final tracker = DuetDetectionTracker(maxMisses: 2);
      tracker.update([box(0.1, 0.1)]);

      // Two empty frames: coasting, no exit yet.
      expect(tracker.update([]).events, isEmpty);
      expect(tracker.update([]).events, isEmpty);
      // Third miss exceeds maxMisses -> exit.
      final f = tracker.update([]);
      final exited = f.events.whereType<DuetObjectExited>().single;
      expect(exited.trackId, 1);
      expect(exited.object, DuetDetectedObject.person);
      expect(tracker.activeTrackCount, 0);
    });

    test('a one-frame flicker does not lose the id', () {
      final tracker = DuetDetectionTracker();
      tracker.update([box(0.1, 0.1)]);
      tracker.update([]); // model missed one frame
      final f = tracker.update([box(0.12, 0.1)]);
      expect(f.tracked.single.trackId, 1);
      expect(f.events, isEmpty);
    });

    test('same position but different class is a different object', () {
      final tracker = DuetDetectionTracker();
      tracker.update([box(0.1, 0.1)]);
      final f = tracker.update(
        [box(0.1, 0.1, object: DuetDetectedObject.dog)],
      );
      // The dog gets a NEW id; the person track coasts.
      expect(f.tracked.single.trackId, 2);
      expect(f.events.whereType<DuetObjectEntered>(), hasLength(1));
    });

    test('greedy matching pairs each track with its best overlap', () {
      final tracker = DuetDetectionTracker();
      tracker.update([box(0.1, 0.1), box(0.5, 0.5)]);
      // Both moved slightly; each must keep its own id.
      final f = tracker.update([box(0.52, 0.5), box(0.12, 0.1)]);
      final byId = {for (final t in f.tracked) t.trackId: t.box};
      expect(byId[1]!.xmin, closeTo(0.12, 1e-9));
      expect(byId[2]!.xmin, closeTo(0.52, 1e-9));
    });

    test('reset drops tracks without exit events', () {
      final tracker = DuetDetectionTracker();
      tracker.update([box(0.1, 0.1)]);
      tracker.reset();
      expect(tracker.activeTrackCount, 0);
      // Next sighting is a fresh id (ids are never reused).
      final f = tracker.update([box(0.1, 0.1)]);
      expect(f.tracked.single.trackId, 2);
      expect(f.events.single, isA<DuetObjectEntered>());
    });

    test('bind skips detector-inactive results and tracks the rest',
        () async {
      final tracker = DuetDetectionTracker();
      final source = Stream<DuetAnalysisResult>.fromIterable([
        // Detector inactive: no detections field -> skipped entirely.
        const DuetAnalysisResult(
          motionDetected: false,
          changePercentage: 0,
          humanDetected: false,
          humanConfidence: 0,
        ),
        DuetAnalysisResult(
          motionDetected: true,
          changePercentage: 0.2,
          humanDetected: false,
          humanConfidence: 0,
          detections: [box(0.1, 0.1)],
        ),
        const DuetAnalysisResult(
          motionDetected: true,
          changePercentage: 0.2,
          humanDetected: false,
          humanConfidence: 0,
          detections: [],
        ),
      ]);

      final frames = await tracker.bind(source).toList();
      expect(frames, hasLength(2));
      expect(frames.first.tracked.single.trackId, 1);
      expect(frames.last.tracked, isEmpty);
    });

    test('iou math sanity', () {
      expect(
        DuetDetectionTracker.iou(box(0, 0), box(0, 0)),
        closeTo(1, 1e-9),
      );
      expect(
        DuetDetectionTracker.iou(box(0, 0), box(0.5, 0.5)),
        0,
      );
      // Half-overlap along one axis: inter 0.1*0.2, union 2*0.04-0.02.
      expect(
        DuetDetectionTracker.iou(box(0, 0), box(0.1, 0)),
        closeTo(0.02 / 0.06, 1e-9),
      );
    });
  });
}
