/// An app that is busy for two seconds during a fast stream must not get all
/// the frames of those seconds at once when it is done: they are dropped and
/// counted. Needs a camera and its permission.
library;

import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _busy = Duration(seconds: 2);
const _burst = Duration(milliseconds: 100);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('frames do not pile up while the app is busy', (tester) async {
    final controller = DuetCameraController();
    addTearDown(controller.dispose);
    await controller.start();
    final frames = <DuetStreamFrame>[];
    final subscription = controller.media.streamFrameStream.listen(frames.add);
    addTearDown(subscription.cancel);

    await controller.startStreaming(const DuetStreamConfig(fps: 30));
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(frames.length, greaterThan(10), reason: 'the stream runs');
    final before = frames.last.droppedFrames;

    frames.clear();
    sleep(_busy);
    await Future<void>.delayed(_burst);
    final burst = frames.length;
    await Future<void>.delayed(const Duration(seconds: 2));
    final dropped = frames.last.droppedFrames - before;
    debugPrint('BUSY_APP|burst=$burst dropped=$dropped');

    expect(burst, lessThan(10));
    expect(dropped, greaterThan(5));
    expect(frames.length, greaterThan(burst + 10), reason: 'it goes on');
  });
}
