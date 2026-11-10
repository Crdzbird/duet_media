import 'dart:async';
import 'dart:ui' show Rect;

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/detections.dart';

void main() {
  late StreamController<DuetAnalysisResult> source;

  setUp(() => source = StreamController<DuetAnalysisResult>.broadcast());
  tearDown(() => source.close());

  /// Counts the empty frames a track survives before its exit event.
  Future<int> emptyFramesUntilExit(Stream<DuetTrackedFrame> tracked) async {
    var exited = false;
    final subscription = tracked.listen((frame) {
      exited = exited || frame.events.whereType<DuetObjectExited>().isNotEmpty;
    });
    source.add(detectionResult(const [personBox]));
    await pumpEventQueue();
    var frames = 0;
    while (!exited && frames < 10) {
      frames++;
      source.add(detectionResult(const []));
      await pumpEventQueue();
    }
    await subscription.cancel();
    return frames;
  }

  test('a second listener does not advance the tracker again', () async {
    final tracked = DuetDetectionTracker().bind(source.stream);
    final other = tracked.listen((_) {});
    addTearDown(other.cancel);

    expect(await emptyFramesUntilExit(tracked), 4);
  });

  test('every listener sees the same enter event', () async {
    final tracked = DuetDetectionTracker().bind(source.stream);
    final seen = <int>[0, 0];
    final first = tracked.listen((f) => seen[0] += f.events.length);
    final second = tracked.listen((f) => seen[1] += f.events.length);
    addTearDown(first.cancel);
    addTearDown(second.cancel);

    source.add(detectionResult(const [personBox]));
    await pumpEventQueue();

    expect(seen, [1, 1]);
  });

  test('the source is released when the last listener leaves', () async {
    final tracked = DuetDetectionTracker().bind(source.stream);
    final subscription = tracked.listen((_) {});
    expect(source.hasListener, isTrue);

    await subscription.cancel();

    expect(source.hasListener, isFalse);
  });

  test('zone frames are shared the same way', () async {
    final monitor = DuetZoneMonitor(
      zones: [
        DuetDetectionZone.rect(
          name: 'all',
          rect: const Rect.fromLTRB(0, 0, 1, 1),
        ),
      ],
    );
    final zones = monitor.bind(DuetDetectionTracker().bind(source.stream));
    final seen = <int>[0, 0];
    final first = zones.listen((f) => seen[0] += f.events.length);
    final second = zones.listen((f) => seen[1] += f.events.length);
    addTearDown(first.cancel);
    addTearDown(second.cancel);

    source.add(detectionResult(const [personBox]));
    await pumpEventQueue();

    expect(seen, [1, 1]);
  });
}
