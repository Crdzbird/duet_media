import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_camera.dart';
import 'support/photo_page.dart';

void main() {
  testWidgets('shows why a photo failed', (tester) async {
    final camera = FakeCamera(photoError: PlatformException(code: 'no_camera'));
    addTearDown(camera.dispose);
    await tester.pumpWidget(MaterialApp(home: PhotoPage(camera: camera)));
    await tester.tap(find.byIcon(Icons.camera_alt));
    await tester.pump();
    expect(find.text('no_camera'), findsOneWidget);
  });

  testWidgets('shows the photo of a camera that works', (tester) async {
    final camera = FakeCamera();
    addTearDown(camera.dispose);
    await camera.start();
    expect(camera.value.state, isA<DuetPreviewing>());
    await tester.pumpWidget(MaterialApp(home: PhotoPage(camera: camera)));
    await tester.tap(find.byIcon(Icons.camera_alt));
    await tester.pump();
    expect(find.text('/photo.jpg'), findsOneWidget);
  });

  test('the guide shows this fake', () {
    String fakeOf(String path) {
      final text = File(path).readAsStringSync();
      final start = text.indexOf('final class FakeCamera');
      return text.substring(start, text.indexOf('\n}\n', start));
    }

    expect(fakeOf('doc/testing.md'), fakeOf('test/support/fake_camera.dart'));
  });
}
