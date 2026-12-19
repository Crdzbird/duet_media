import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/call_spy.dart';

final class _Platform extends CallSpy implements DuetMediaPlatform {}

final class _Media extends CallSpy implements DuetMedia {}

final class _Controller extends CallSpy implements DuetCameraController {}

/// A class that takes its methods from a mixin hands null to a mock in place
/// of the default value of an argument, and the mocks of an app stop matching.
void main() {
  test('a mock sees the default arguments', () async {
    final platform = _Platform();
    final media = _Media();
    final controller = _Controller();
    await platform.takePicture();
    await media.takePicture();
    await controller.takePicture();
    for (final spy in [platform, media, controller]) {
      expect(spy.arguments[#flash], DuetFlashMode.off);
    }
  });
}
