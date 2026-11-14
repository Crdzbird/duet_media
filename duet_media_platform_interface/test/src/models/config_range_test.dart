import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('out-of-range values are rejected in debug builds', () {
    expect(() => DuetStreamConfig(fps: 0), throwsAssertionError);
    expect(() => DuetResolutionConfig(fps: 0), throwsAssertionError);
    expect(
      () => DuetDetectionActions(photoJpegQuality: 0),
      throwsAssertionError,
    );
    expect(
      () => DuetFrameAnalysisConfig(analysisThreads: 9),
      throwsAssertionError,
    );
  });
}
