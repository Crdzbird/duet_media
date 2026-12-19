import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/two_camera_controller.dart';
import '../support/two_camera_host_api.dart';

void main() {
  Future<Size> pictureSize(WidgetTester tester, DuetPreviewFit fit) async {
    final controller = await previewingController(TwoCameraHostApi());
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: DuetCameraView(controller: controller, fit: fit),
        ),
      ),
    );
    return tester.getSize(find.byType(GestureDetector));
  }

  testWidgets('contain shows the whole picture', (tester) async {
    final size = await pictureSize(tester, DuetPreviewFit.contain);
    expect(size.height, 600);
    expect(size.width, closeTo(337.5, 0.1));
  });

  testWidgets('cover fills the space in the shape of the picture', (
    tester,
  ) async {
    final size = await pictureSize(tester, DuetPreviewFit.cover);
    expect(size.width, 800);
    expect(size.height, closeTo(800 * 16 / 9, 0.1));
  });
}
