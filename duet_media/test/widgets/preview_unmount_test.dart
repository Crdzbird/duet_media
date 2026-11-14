import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_host_api.dart';
import '../support/real_media.dart';

void main() {
  testWidgets('a tap that outlives the preview does not call back', (
    tester,
  ) async {
    final host = FakeHostApi()..gate = Completer<void>();
    var focusCallbacks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: DuetCameraPreview(
          media: realMedia(host),
          textureIds: const DuetTextureIds(primary: 1),
          doubleTapResetsZoom: false,
          enableLongPressLock: false,
          onFocusPointSet: (_) => focusCallbacks++,
        ),
      ),
    );

    await tester.tap(find.byType(DuetCameraPreview));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    host.gate!.complete();
    await tester.pump();

    expect(focusCallbacks, 0);
    expect(tester.takeException(), isNull);
  });
}
