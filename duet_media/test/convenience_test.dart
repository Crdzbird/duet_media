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

  group('supportsObjectDetection', () {
    // The point of the flag (roadmap D6): an app reads the detection-free
    // state instead of inferring it from a failed model load.
    test('defaults to false, so omitting it never overpromises', () {
      const caps = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [back],
      );
      expect(caps.supportsObjectDetection, isFalse);
    });

    test('is independent of the camera capabilities around it', () {
      const detectionFree = DuetDeviceCapabilities(
        supportsDualCamera: true,
        maxSingleResolution: DuetResolutionPreset.fhd1080,
        maxDualResolution: DuetResolutionPreset.hd720,
        cameras: [front, back],
      );
      const withDetection = DuetDeviceCapabilities(
        supportsDualCamera: true,
        maxSingleResolution: DuetResolutionPreset.fhd1080,
        maxDualResolution: DuetResolutionPreset.hd720,
        cameras: [front, back],
        supportsObjectDetection: true,
      );
      // A capable dual camera says nothing about the detection runtime —
      // that is a packaging decision, not a hardware one.
      expect(detectionFree.supportsObjectDetection, isFalse);
      expect(withDetection.supportsObjectDetection, isTrue);
      expect(detectionFree.backCamera, withDetection.backCamera);
    });

    test('participates in equality, so a build change is observable', () {
      const a = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [back],
      );
      const b = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [back],
        supportsObjectDetection: true,
      );
      expect(a, isNot(b));
    });
  });
}
