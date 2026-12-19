import 'package:duet_media/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show ApiLensDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/camera_device.dart';
import '../../support/native_events.dart';
import '../../support/settle.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget camera) async {
    await tester.pumpWidget(MaterialApp(home: camera));
    await settle(tester);
  }

  testWidgets('opens the back camera, shows it and closes it', (tester) async {
    final device = CameraDevice.install(CameraDevice());
    await show(tester, const DuetCamera());
    expect(device.calls, ['open back', 'startPreview']);
    expect(find.byType(DuetCameraView), findsOneWidget);

    await show(tester, const SizedBox());
    expect(device.isOpen, isFalse);
  });

  testWidgets('shows the placeholder until the camera is open', (tester) async {
    CameraDevice.install(CameraDevice());
    await tester.pumpWidget(
      const MaterialApp(home: DuetCamera(placeholder: Text('wait'))),
    );
    expect(find.text('wait'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('wait'), findsNothing);
  });

  testWidgets('opens the camera there is when the side is missing', (
    tester,
  ) async {
    final device = CameraDevice.install(
      CameraDevice(lenses: [ApiLensDirection.front]),
    );
    await show(tester, const DuetCamera());
    expect(device.calls.first, 'open front');
  });

  testWidgets('shows both cameras, and one where two are not possible', (
    tester,
  ) async {
    final able = CameraDevice.install(CameraDevice(hasDual: true));
    await show(tester, const DuetCamera(dual: true));
    expect(able.calls.first, 'open both');
    expect(find.byType(DuetCameraView), findsNWidgets(2));
    await show(tester, const SizedBox());

    final unable = CameraDevice.install(CameraDevice());
    await show(tester, const DuetCamera(dual: true));
    expect(unable.calls.first, 'open back');
    expect(find.byType(DuetCameraView), findsOneWidget);
  });

  testWidgets('says why there is no camera, and tries again on a tap', (
    tester,
  ) async {
    final device = CameraDevice.install(CameraDevice())..refusal = denied;
    DuetCameraController? opened;
    await show(tester, DuetCamera(onReady: (camera) => opened = camera));
    expect(find.textContaining('may not use the camera'), findsOneWidget);

    device.refusal = null;
    await tester.tap(find.textContaining('may not use the camera'));
    await tester.pumpAndSettle();
    expect(find.byType(DuetCameraView), findsOneWidget);
    expect(opened?.value.lastError, isNull);
  });

  testWidgets('lets the app show the error its own way', (tester) async {
    CameraDevice.install(CameraDevice(lenses: []));
    await show(
      tester,
      DuetCamera(errorBuilder: (context, error, retry) => Text('$error')),
    );
    expect(find.textContaining('has no camera'), findsOneWidget);
  });

  testWidgets('builds the buttons again when the camera changes', (
    tester,
  ) async {
    CameraDevice.install(CameraDevice());
    await show(
      tester,
      DuetCamera(
        builder: (context, controller) =>
            Text(controller.value.isRecording ? 'Stop' : 'Record'),
      ),
    );
    expect(find.text('Record'), findsOneWidget);

    await sendState('recording');
    await tester.pumpAndSettle();
    expect(find.text('Stop'), findsOneWidget);
  });

  testWidgets('opens again when the camera was taken, and is ready once', (
    tester,
  ) async {
    final device = CameraDevice.install(CameraDevice());
    var ready = 0;
    await show(tester, DuetCamera(onReady: (_) => ready++));
    device.calls.clear();

    await sendCaptureError(DuetErrorCode.cameraDisconnected);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(device.calls, ['startPreview']);
    expect(ready, 1);
  });
}
