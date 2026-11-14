import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_host_api.dart';
import '../support/native_events.dart';
import '../support/real_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const quiet = Duration(milliseconds: 40);
  late DuetMedia media;
  late DuetIncidentRecorder recorder;
  late List<DuetIncident> incidents;

  setUp(() {
    media = realMedia(FakeHostApi());
    recorder = DuetIncidentRecorder(media: media, quietPeriod: quiet)..start();
    incidents = [];
    recorder.incidents.listen(incidents.add);
  });

  tearDown(() => recorder.dispose());

  test('groups detections and their photo into one incident', () async {
    await sendPersonDetection('back', score: 0.6);
    await sendPersonDetection('front', score: 0.9);
    await sendPhoto('/p.jpg', 'back');
    expect(recorder.isOpen, isTrue);

    await Future<void>.delayed(quiet * 3);

    final incident = incidents.single;
    expect(incident.objects, {DuetDetectedObject.person});
    expect(incident.cameraIds, {'back', 'front'});
    expect(incident.peakScore, closeTo(0.9, 1e-6));
    expect(incident.photoPaths, ['/p.jpg']);
    expect(incident.hasMedia, isTrue);
    expect(recorder.isOpen, isFalse);
  });

  test('a new detection keeps the incident open', () async {
    await sendPersonDetection('back');
    await Future<void>.delayed(quiet ~/ 2);
    await sendPersonDetection('back');
    await Future<void>.delayed(quiet ~/ 2);

    expect(incidents, isEmpty);
  });

  test('media outside an incident is ignored', () async {
    await sendPhoto('/stray.jpg', 'back');
    await sendPersonDetection('back');
    await Future<void>.delayed(quiet * 3);

    expect(incidents.single.photoPaths, isEmpty);
  });

  test('waits for a recording that is still running', () async {
    await sendPersonDetection('back');
    await sendState('recording');
    await Future<void>.delayed(quiet * 3);
    expect(incidents, isEmpty);

    await sendVideoFile('/clip.mp4', 'back');
    await sendState('previewing');
    await Future<void>.delayed(const Duration(milliseconds: 1200));

    expect(incidents.single.videoPaths, ['/clip.mp4']);
  });

  test('dispose delivers an open incident', () async {
    await sendPersonDetection('back');
    final delivered = recorder.incidents.first;

    await recorder.dispose();

    expect((await delivered).cameraIds, {'back'});
  });
}
