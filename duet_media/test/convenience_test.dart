import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const back = DuetCameraDescription(
    id: 'back0',
    lensDirection: DuetLensDirection.back,
    sensorOrientation: 90,
  );
  const front = DuetCameraDescription(
    id: 'front0',
    lensDirection: DuetLensDirection.front,
    sensorOrientation: 270,
  );

  group('capability lookups', () {
    const caps = DuetDeviceCapabilities(
      supportsDualCamera: true,
      maxSingleResolution: DuetResolutionPreset.fhd1080,
      cameras: [front, back],
    );

    test('finds cameras by lens regardless of list order', () {
      expect(caps.backCamera, back);
      expect(caps.frontCamera, front);
      expect(caps.hasFrontCamera, isTrue);
    });

    test('finds a camera by id', () {
      expect(caps.cameraById('back0'), back);
      expect(caps.cameraById('nope'), isNull);
    });

    test('reports a missing front camera rather than throwing', () {
      const backOnly = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [back],
      );
      expect(backOnly.frontCamera, isNull);
      expect(backOnly.hasFrontCamera, isFalse);
      expect(backOnly.backCamera, back);
    });
  });
}
