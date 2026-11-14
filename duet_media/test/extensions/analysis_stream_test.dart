import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/detections.dart';

void main() {
  late StreamController<DuetAnalysisResult> source;

  setUp(() => source = StreamController<DuetAnalysisResult>.broadcast());
  tearDown(() => source.close());

  DuetAnalysisResult detected(String cameraId, DuetDetectedObject object) =>
      DuetAnalysisResult(
        motionDetected: true,
        changePercentage: 0.2,
        humanDetected: false,
        humanConfidence: 0,
        objectDetected: true,
        objectType: object,
        objectScore: 0.8,
        cameraId: cameraId,
      );

  test('forCamera and whereObject select matching results', () async {
    final seen = <String?>[];
    final subscription = source.stream
        .forCamera('back')
        .whereObject(DuetDetectedObject.person)
        .listen((result) => seen.add(result.cameraId));
    addTearDown(subscription.cancel);

    source
      ..add(detected('front', DuetDetectedObject.person))
      ..add(detected('back', DuetDetectedObject.dog))
      ..add(detected('back', DuetDetectedObject.person));
    await pumpEventQueue();

    expect(seen, ['back']);
  });

  test('withDetections drops frames where nothing matched', () async {
    final seen = <DuetAnalysisResult>[];
    final subscription = source.stream.withDetections.listen(seen.add);
    addTearDown(subscription.cancel);

    source
      ..add(detectionResult(const []))
      ..add(detected('back', DuetDetectedObject.person));
    await pumpEventQueue();

    expect(seen, hasLength(1));
  });

  test('latestEvery passes the first event and then only the newest', () async {
    final seen = <String?>[];
    final subscription = source.stream
        .latestEvery(const Duration(milliseconds: 40))
        .listen((result) => seen.add(result.cameraId));
    addTearDown(subscription.cancel);

    source
      ..add(detectionResult(const [], cameraId: 'a'))
      ..add(detectionResult(const [], cameraId: 'b'))
      ..add(detectionResult(const [], cameraId: 'c'));
    await pumpEventQueue();
    expect(seen, ['a']);

    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(seen, ['a', 'c']);
  });
}
