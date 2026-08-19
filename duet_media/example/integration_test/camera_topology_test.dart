// Roadmap N1: dumps the device's real camera topology.
//
// Part 4 (beyond two cameras) is gated on this — specifically on whether
// getConcurrentCameraIds() ever returns a set larger than 2, which no
// amount of adb dumpsys can answer because it is an in-process API.
//
//   flutter test integration_test/camera_topology_test.dart -d <device>
//
// Needs no camera permission and opens no session: characteristics and
// concurrency sets are metadata.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('duet_media_example/camera_topology');

  testWidgets('reports the camera topology', (tester) async {
    final raw = await channel.invokeMethod<String>('probe');
    expect(raw, isNotNull);

    // Printed rather than asserted: this test is a measurement, and the
    // answer is different on every device. Asserting a shape here would
    // just encode one device's hardware.
    // ignore: avoid_print
    print('N1_TOPOLOGY_BEGIN\n$raw\nN1_TOPOLOGY_END');

    final json = jsonDecode(raw!) as Map<String, dynamic>;
    final ids = json['cameraIdList'] as List;
    final maxConcurrent = json['maxConcurrentCameras'] as int;

    // One grep-able line for the runner script.
    // ignore: avoid_print
    print(
      'N1_SUMMARY device=${json["device"]} '
      'cameras=${ids.length} maxConcurrent=$maxConcurrent',
    );

    expect(ids, isNotEmpty, reason: 'a device must expose some camera');
  });
}
