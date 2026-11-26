import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every wire value the native sessions send parses', () {
    const wire = {
      'disconnected': DuetCameraLossReason.disconnected,
      'inUse': DuetCameraLossReason.inUse,
      'maxCamerasInUse': DuetCameraLossReason.maxCamerasInUse,
      'disabled': DuetCameraLossReason.disabled,
      'notAvailableInBackground': DuetCameraLossReason.notAvailableInBackground,
      'systemPressure': DuetCameraLossReason.systemPressure,
      'deviceError': DuetCameraLossReason.deviceError,
      'serviceError': DuetCameraLossReason.serviceError,
      'permissionDenied': DuetCameraLossReason.permissionDenied,
      'unknown': DuetCameraLossReason.unknown,
    };
    for (final entry in wire.entries) {
      expect(DuetCameraLossReason.fromWire(entry.key), entry.value);
    }
  });

  test('null and unknown values parse to unknown', () {
    expect(DuetCameraLossReason.fromWire(null), DuetCameraLossReason.unknown);
    expect(DuetCameraLossReason.fromWire('x'), DuetCameraLossReason.unknown);
  });

  test('only another client holding the camera is contention', () {
    final contention = DuetCameraLossReason.values
        .where((reason) => reason.isContention)
        .toSet();
    expect(contention, {
      DuetCameraLossReason.disconnected,
      DuetCameraLossReason.inUse,
      DuetCameraLossReason.maxCamerasInUse,
    });
  });

  test('CameraUnavailable equality includes the reason', () {
    const a = CameraUnavailable(
      message: 'm',
      reason: DuetCameraLossReason.inUse,
    );
    const b = CameraUnavailable(
      message: 'm',
      reason: DuetCameraLossReason.disabled,
    );
    expect(a, isNot(b));
    expect(
      a,
      const CameraUnavailable(message: 'm', reason: DuetCameraLossReason.inUse),
    );
  });
}
