import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/detections.dart';

void main() {
  const back = DuetCameraDescription(
    id: '0',
    lensDirection: DuetLensDirection.back,
    sensorOrientation: 90,
  );
  const front = DuetCameraDescription(
    id: '1',
    lensDirection: DuetLensDirection.front,
    sensorOrientation: 270,
  );

  test('box geometry', () {
    expect(personBox.width, closeTo(0.4, 1e-9));
    expect(personBox.area, closeTo(0.16, 1e-9));
    expect(personBox.center, const Offset(0.3, 0.3));
    expect(personBox.iou(personBox), 1);
  });

  test('toUpright rotates a sensor-space box into what the user sees', () {
    const tall = DuetDetectionBox(
      object: DuetDetectedObject.person,
      score: 0.9,
      ymin: 0.4,
      xmin: 0.1,
      ymax: 0.6,
      xmax: 0.9,
    );

    final upright = tall.toUpright(rotationDegrees: 90);

    expect(upright.width, closeTo(0.2, 1e-9));
    expect(upright.height, closeTo(0.8, 1e-9));
    expect(upright.ymax, closeTo(0.9, 1e-9));
    expect(upright.object, DuetDetectedObject.person);
  });

  test('toUpright mirrors after rotating', () {
    final mirrored = personBox.toUpright(rotationDegrees: 0, mirrored: true);

    expect(mirrored.xmin, closeTo(0.5, 1e-9));
    expect(mirrored.xmax, closeTo(0.9, 1e-9));
  });

  test('upright rotation follows the documented rule per lens', () {
    expect(back.uprightRotation(0), 90);
    expect(back.uprightRotation(90), 0);
    expect(front.uprightRotation(0), 270);
    expect(front.uprightRotation(90), 0);
    expect(front.isFrontFacing, isTrue);
    expect(back.isFrontFacing, isFalse);
  });

  test('recording state checks', () {
    expect(const DuetRecording().isRecording, isTrue);
    expect(const DuetPaused().isRecording, isTrue);
    expect(const DuetPaused().isPaused, isTrue);
    expect(const DuetRecording().isPreviewing, isTrue);
    expect(const DuetPreviewing().canRecord, isTrue);
    expect(const DuetRecording().canRecord, isFalse);
    expect(const DuetError(message: 'x').hasError, isTrue);
  });

  test('copyWith replaces, keeps and clears', () {
    const config = DuetFrameAnalysisConfig(modelPath: '/m.tflite');

    final changed = config.copyWith(skipFrames: 1, modelPath: () => null);

    expect(changed.skipFrames, 1);
    expect(changed.modelPath, isNull);
    expect(changed.detectionThreshold, config.detectionThreshold);
    expect(config.copyWith(), config);
    expect(const DuetStreamConfig().copyWith(fps: 10).fps, 10);
    expect(
      const DuetDetectionActions().copyWith(takePhoto: true).takePhoto,
      isTrue,
    );
    expect(const DuetResolutionConfig().copyWith(fps: 60).fps, 60);
  });

  test('out-of-range values are rejected in debug builds', () {
    expect(() => DuetStreamConfig(jpegQuality: 0), throwsAssertionError);
    expect(
      () => DuetFrameAnalysisConfig(detectionThreshold: 1.5),
      throwsAssertionError,
    );
  });
}
