import 'package:duet_media/duet_media.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Media extends Mock implements DuetMedia {}

void main() {
  late _Media media;

  setUpAll(() {
    registerFallbackValue(DuetFocusMode.auto);
    registerFallbackValue(DuetExposureMode.auto);
  });

  setUp(() {
    media = _Media();
    Future<void> done(Invocation _) async {}
    when(
      () => media.setFocusPoint(any(), cameraId: any(named: 'cameraId')),
    ).thenAnswer(done);
    when(
      () => media.setExposurePoint(any(), cameraId: any(named: 'cameraId')),
    ).thenAnswer(done);
    when(
      () => media.setFocusMode(any(), cameraId: any(named: 'cameraId')),
    ).thenAnswer(done);
    when(
      () => media.setExposureMode(any(), cameraId: any(named: 'cameraId')),
    ).thenAnswer(done);
  });

  Widget preview({String? cameraId, bool focuses = true}) => Directionality(
    textDirection: TextDirection.ltr,
    child: DuetCameraPreview(
      media: media,
      textureIds: const DuetTextureIds(primary: 1),
      cameraId: cameraId,
      enableTapToFocus: focuses,
      doubleTapResetsZoom: false,
    ),
  );

  Future<void> lock(WidgetTester tester) async {
    await tester.longPress(find.byType(DuetCameraPreview));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester) async {
    await tester.tap(find.byType(DuetCameraPreview));
    await tester.pumpAndSettle();
  }

  testWidgets('a tap ends the lock also without tap to focus', (tester) async {
    await tester.pumpWidget(preview(focuses: false));
    await lock(tester);
    clearInteractions(media);
    await tap(tester);
    verify(() => media.setFocusMode(DuetFocusMode.auto)).called(1);
    verifyNever(() => media.setFocusPoint(any()));
    clearInteractions(media);
    await tap(tester);
    verifyNever(() => media.setFocusMode(any()));
  });

  testWidgets('a lock does not follow to another camera', (tester) async {
    await tester.pumpWidget(preview(cameraId: '0'));
    await lock(tester);
    await tester.pumpWidget(preview(cameraId: '1'));
    clearInteractions(media);
    await tap(tester);
    verify(() => media.setFocusPoint(any(), cameraId: '1')).called(1);
    verifyNever(
      () => media.setFocusMode(any(), cameraId: any(named: 'cameraId')),
    );
  });
}
