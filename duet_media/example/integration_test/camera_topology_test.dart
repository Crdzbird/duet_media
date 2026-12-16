/// Prints which cameras the device has and which of them can run together.
///
/// Opens no camera and needs no permission. It only measures: the answer is
/// different on every device.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('duet_media_example/camera_topology');

  testWidgets('reports the camera topology', (tester) async {
    final raw = await channel.invokeMethod<String>('probe');
    expect(raw, isNotNull);

    debugPrint('N1_TOPOLOGY_BEGIN\n$raw\nN1_TOPOLOGY_END');

    final json = jsonDecode(raw!) as Map<String, dynamic>;
    final ids = json['cameraIdList'] as List;
    final maxConcurrent = json['maxConcurrentCameras'] as int;

    debugPrint(
      'N1_SUMMARY device=${json["device"]} '
      'cameras=${ids.length} maxConcurrent=$maxConcurrent',
    );

    expect(ids, isNotEmpty, reason: 'a device must expose some camera');
  });
}
