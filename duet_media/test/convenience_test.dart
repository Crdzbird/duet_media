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

  group('camerasFacing (N10)', () {
    const front2 = DuetCameraDescription(
      id: 'front1',
      lensDirection: DuetLensDirection.front,
      sensorOrientation: 270,
    );
    const threeCameras = DuetDeviceCapabilities(
      supportsDualCamera: false,
      maxSingleResolution: DuetResolutionPreset.fhd1080,
      cameras: [back, front, front2],
    );

    test('returns every camera on a side, not just the first', () {
      expect(threeCameras.camerasFacing(DuetLensDirection.front), [
        front,
        front2,
      ]);
      expect(threeCameras.camerasFacing(DuetLensDirection.back), [back]);
    });

    test('frontCamera still returns only the first - the lossy shortcut', () {
      expect(threeCameras.frontCamera, front);
      expect(threeCameras.camerasFacing(DuetLensDirection.front).length, 2);
    });

    test('preserves the order the platform reported', () {
      const reversed = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [front2, front],
      );
      expect(reversed.camerasFacing(DuetLensDirection.front), [front2, front]);
    });

    test('is empty rather than null when the side has no camera', () {
      const backOnly = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [back],
      );
      expect(backOnly.camerasFacing(DuetLensDirection.front), isEmpty);
    });
  });

  group('maxConcurrentCameras', () {
    test('defaults to 1 - one camera is always runnable', () {
      const caps = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [back],
      );
      expect(caps.maxConcurrentCameras, 1);
      expect(caps.supportsConcurrentCameras, isFalse);
    });

    test('is independent of the camera count - the whole point', () {
      const threeCamerasNoConcurrency = DuetDeviceCapabilities(
        supportsDualCamera: false,
        maxSingleResolution: DuetResolutionPreset.fhd1080,
        cameras: [back, front, front],
      );
      expect(threeCamerasNoConcurrency.cameras.length, 3);
      expect(threeCamerasNoConcurrency.maxConcurrentCameras, 1);
      expect(threeCamerasNoConcurrency.supportsConcurrentCameras, isFalse);

      const twoCamerasWithDual = DuetDeviceCapabilities(
        supportsDualCamera: true,
        maxSingleResolution: DuetResolutionPreset.fhd1080,
        cameras: [back, front],
        maxConcurrentCameras: 2,
      );
      expect(twoCamerasWithDual.cameras.length, 2);
      expect(twoCamerasWithDual.maxConcurrentCameras, 2);
      expect(twoCamerasWithDual.supportsConcurrentCameras, isTrue);
    });

    test('concurrent sets are combinations, not a pool', () {
      const caps = DuetDeviceCapabilities(
        supportsDualCamera: true,
        maxSingleResolution: DuetResolutionPreset.hd720,
        cameras: [back, front],
        maxConcurrentCameras: 2,
        concurrentCameraSets: [
          ['0', '1'],
          ['0', '2'],
        ],
      );
      expect(caps.concurrentCameraSets, hasLength(2));
      expect(
        caps.concurrentCameraSets.any(
          (s) => s.contains('1') && s.contains('2'),
        ),
        isFalse,
      );
    });
  });

  group('supportsObjectDetection', () {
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
