import 'package:duet_media/duet_media.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/two_camera_controller.dart';
import '../support/two_camera_host_api.dart';

void main() {
  Widget preview({required bool upright, DuetCameraController? controller}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: DuetCameraPreview(
          media: controller?.media ?? DuetMedia(),
          controller: controller,
          textureIds: DuetTextureIds(
            primary: 1,
            primaryOrientation: 90,
            texturesAreUpright: upright,
          ),
          overlay: const SizedBox.expand(key: ValueKey('overlay')),
        ),
      );

  /// Where the point at the top left of [finder] ends up, seen from its center.
  Offset topLeftOf(WidgetTester tester, Finder finder) {
    final box = tester.renderObject<RenderBox>(finder);
    final moved = box.localToGlobal(Offset.zero);
    final center = box.localToGlobal(box.size.center(Offset.zero));
    return Offset((moved - center).dx.sign, (moved - center).dy.sign);
  }

  testWidgets('a texture as the sensor sees it turns upright', (tester) async {
    await tester.pumpWidget(preview(upright: false));
    expect(topLeftOf(tester, find.byType(Texture)), const Offset(1, -1));
  });

  testWidgets('an upright texture stays upright', (tester) async {
    await tester.pumpWidget(preview(upright: true));
    expect(topLeftOf(tester, find.byType(Texture)), const Offset(-1, -1));
  });

  testWidgets('the overlay does not depend on the texture', (tester) async {
    const overlay = ValueKey('overlay');
    await tester.pumpWidget(preview(upright: false));
    final before = topLeftOf(tester, find.byKey(overlay));
    await tester.pumpWidget(preview(upright: true));
    expect(topLeftOf(tester, find.byKey(overlay)), before);
  });

  testWidgets('a front camera loses the mirroring of Flutter', (tester) async {
    final host = TwoCameraHostApi();
    final controller = (await tester.runAsync(
      () => previewingController(host),
    ))!;
    await tester.runAsync(controller.flipCamera);
    await tester.pumpWidget(preview(upright: true, controller: controller));
    final flips = find.ancestor(
      of: find.byType(Texture),
      matching: find.byType(Transform),
    );
    expect(flips, findsOneWidget);
    await tester.runAsync(controller.dispose);
  });
}
