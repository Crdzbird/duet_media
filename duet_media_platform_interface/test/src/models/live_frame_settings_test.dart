import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const box = DuetLiveFrameSize.bounds(width: 640, height: 480);

  group('DuetLiveFrameSize', () {
    test('long edge and box are value types with only their own fields', () {
      const edge = DuetLiveFrameSize.longEdge(1280);
      expect(edge, const DuetLiveFrameSize.longEdge(1280));
      expect(edge.maxWidth, isNull);
      expect(edge.maxHeight, isNull);
      expect(box.longEdge, isNull);
      expect(box, isNot(edge));
    });

    test('rejects sizes below two pixels', () {
      expect(() => DuetLiveFrameSize.longEdge(1), throwsAssertionError);
      expect(
        () => DuetLiveFrameSize.bounds(width: 640, height: 0),
        throwsAssertionError,
      );
    });
  });

  group('DuetLiveAspectRatio', () {
    test('fixed ratios are width over height', () {
      expect(DuetLiveAspectRatio.fourByThree.widthOverHeight, 4 / 3);
      expect(DuetLiveAspectRatio.sixteenByNine.widthOverHeight, 16 / 9);
      expect(DuetLiveAspectRatio.square.widthOverHeight, 1);
    });

    test('sensor is the only ratio without a value', () {
      expect(DuetLiveAspectRatio.sensor.isSensor, isTrue);
      expect(DuetLiveAspectRatio.sensor.widthOverHeight, isNull);
      expect(DuetLiveAspectRatio.square.isSensor, isFalse);
    });

    test('a free ratio equals the fixed ratio with the same value', () {
      final sides = [16, 9];
      final widthOverHeight = sides.first / sides.last;
      expect(
        DuetLiveAspectRatio.free(widthOverHeight),
        DuetLiveAspectRatio.sixteenByNine,
      );
      expect(() => DuetLiveAspectRatio.free(0), throwsAssertionError);
    });
  });

  group('DuetLiveFrameSettings', () {
    test('defaults to the sensor ratio and quality 70', () {
      const settings = DuetLiveFrameSettings(size: box);
      expect(settings.aspectRatio, DuetLiveAspectRatio.sensor);
      expect(settings.jpegQuality, 70);
    });

    test('rejects a quality outside 1 to 100', () {
      expect(
        () => DuetLiveFrameSettings(size: box, jpegQuality: 0),
        throwsAssertionError,
      );
    });

    test('copyWith replaces fields and keeps the rest', () {
      const settings = DuetLiveFrameSettings(size: box, jpegQuality: 60);
      final square = settings.copyWith(aspectRatio: DuetLiveAspectRatio.square);
      expect(square.aspectRatio, DuetLiveAspectRatio.square);
      expect(square.size, box);
      expect(square.jpegQuality, 60);
      expect(settings.copyWith(), settings);
    });
  });

  group('DuetStreamConfig.live', () {
    test('is null by default, so nothing changes for existing callers', () {
      expect(const DuetStreamConfig().live, isNull);
    });

    test('takes part in equality and copyWith', () {
      const live = DuetLiveFrameSettings(size: box);
      const config = DuetStreamConfig(live: live);
      expect(config, isNot(const DuetStreamConfig()));
      expect(config.copyWith(fps: 9).live, live);
      expect(config.copyWith(live: () => null).live, isNull);
      expect(const DuetStreamConfig().copyWith(live: () => live), config);
    });
  });
}
