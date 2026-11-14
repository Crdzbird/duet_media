import 'dart:async';
import 'dart:ui' show Rect;

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/detections.dart';

void main() {
  late StreamController<DuetAnalysisResult> source;

  setUp(() => source = StreamController<DuetAnalysisResult>.broadcast());
  tearDown(() => source.close());

  test('tracked and entered report an object once', () async {
    final entered = <DuetObjectEntered>[];
    final subscription = source.stream.tracked().entered.listen(entered.add);
    addTearDown(subscription.cancel);

    source
      ..add(detectionResult(const [personBox]))
      ..add(detectionResult(const [personBox]));
    await pumpEventQueue();

    expect(entered, hasLength(1));
  });

  test('inZones reports the zone a tracked object is in', () async {
    final zone = DuetDetectionZone.rect(
      name: 'all',
      rect: const Rect.fromLTRB(0, 0, 1, 1),
    );
    final frames = <DuetZoneFrame>[];
    final subscription = source.stream
        .tracked()
        .inZones([zone])
        .listen(
          frames.add,
        );
    addTearDown(subscription.cancel);

    source.add(detectionResult(const [personBox]));
    await pumpEventQueue();

    expect(frames.single.occupancy['all'], hasLength(1));
  });
}
