import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockDuetMediaPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements DuetMediaPlatform {}

void main() {
  late MockDuetMediaPlatform mockPlatform;
  late DuetMedia media;

  const dualIds = DuetTextureIds(
    primary: 1,
    secondary: 2,
    primaryWidth: 1280,
    primaryHeight: 720,
    secondaryWidth: 1280,
    secondaryHeight: 720,
  );
  const singleIds = DuetTextureIds(primary: 7);

  setUp(() {
    mockPlatform = MockDuetMediaPlatform();
    media = DuetMedia(platform: mockPlatform);
    when(() => mockPlatform.setZoom(any(), cameraId: any(named: 'cameraId')))
        .thenAnswer((_) async {});
    when(
      () => mockPlatform.setFocusPoint(
        any(),
        cameraId: any(named: 'cameraId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => mockPlatform.setExposurePoint(
        any(),
        cameraId: any(named: 'cameraId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => mockPlatform.setFocusMode(
        any(),
        cameraId: any(named: 'cameraId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => mockPlatform.setExposureMode(
        any(),
        cameraId: any(named: 'cameraId'),
      ),
    ).thenAnswer((_) async {});
  });

  setUpAll(() {
    registerFallbackValue(DuetFocusMode.auto);
    registerFallbackValue(DuetExposureMode.auto);
  });

  Widget host(Widget child) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 400, height: 300, child: child),
          ),
        ),
      );

  group('long-press AE/AF lock', () {
    testWidgets('long-press focuses, exposes, then locks both',
        (tester) async {
      var locked = false;
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            // Double-tap holds single taps for its detection window, which
            // test timers never advance past — same as the tap tests.
            doubleTapResetsZoom: false,
            onLockChanged: (l) => locked = l,
          ),
        ),
      );
      final center = tester.getCenter(find.byType(DuetCameraPreview));
      final gesture = await tester.startGesture(center);
      // Hold past the long-press timeout without moving.
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pumpAndSettle();

      verify(
        () => mockPlatform.setFocusPoint(
          any(),
          cameraId: any(named: 'cameraId'),
        ),
      ).called(1);
      verify(
        () => mockPlatform.setFocusMode(
          DuetFocusMode.locked,
          cameraId: any(named: 'cameraId'),
        ),
      ).called(1);
      verify(
        () => mockPlatform.setExposureMode(
          DuetExposureMode.locked,
          cameraId: any(named: 'cameraId'),
        ),
      ).called(1);
      expect(locked, isTrue);
      // The tap-up ending the press must NOT immediately release the lock.
      verifyNever(
        () => mockPlatform.setFocusMode(
          DuetFocusMode.auto,
          cameraId: any(named: 'cameraId'),
        ),
      );
    });

    testWidgets('the next tap releases the lock and refocuses',
        (tester) async {
      var locked = false;
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            // Double-tap holds single taps for its detection window, which
            // test timers never advance past — same as the tap tests.
            doubleTapResetsZoom: false,
            onLockChanged: (l) => locked = l,
          ),
        ),
      );
      final center = tester.getCenter(find.byType(DuetCameraPreview));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(locked, isTrue);

      await tester.tapAt(center + const Offset(30, 0));
      await tester.pumpAndSettle();

      verify(
        () => mockPlatform.setFocusMode(
          DuetFocusMode.auto,
          cameraId: any(named: 'cameraId'),
        ),
      ).called(1);
      verify(
        () => mockPlatform.setExposureMode(
          DuetExposureMode.auto,
          cameraId: any(named: 'cameraId'),
        ),
      ).called(1);
      expect(locked, isFalse);
      // Focus point sent twice: once by the long-press, once by the tap.
      verify(
        () => mockPlatform.setFocusPoint(
          any(),
          cameraId: any(named: 'cameraId'),
        ),
      ).called(2);
    });

    testWidgets('a moving press never locks', (tester) async {
      var lockChanges = 0;
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            enableTapToFocus: false,
            onLockChanged: (_) => lockChanges++,
          ),
        ),
      );
      final center = tester.getCenter(find.byType(DuetCameraPreview));
      final gesture = await tester.startGesture(center);
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(lockChanges, 0);
      verifyNever(
        () => mockPlatform.setFocusMode(
          any(),
          cameraId: any(named: 'cameraId'),
        ),
      );
    });
  });

  group('DuetCameraPreview rendering', () {
    testWidgets('renders the primary texture', (tester) async {
      await tester.pumpWidget(
        host(DuetCameraPreview(media: media, textureIds: dualIds)),
      );
      final texture = tester.widget<Texture>(find.byType(Texture));
      expect(texture.textureId, 1);
    });

    testWidgets('renders the secondary texture when requested',
        (tester) async {
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            camera: DuetPreviewCamera.secondary,
          ),
        ),
      );
      final texture = tester.widget<Texture>(find.byType(Texture));
      expect(texture.textureId, 2);
    });

    testWidgets('secondary on a single session renders nothing',
        (tester) async {
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: singleIds,
            camera: DuetPreviewCamera.secondary,
          ),
        ),
      );
      expect(find.byType(Texture), findsNothing);
    });

    testWidgets('applies the sensor rotation as quarter turns',
        (tester) async {
      const rotatedIds = DuetTextureIds(
        primary: 1,
        primaryOrientation: 90,
        primaryWidth: 1280,
        primaryHeight: 720,
      );
      await tester.pumpWidget(
        host(DuetCameraPreview(media: media, textureIds: rotatedIds)),
      );
      final rotated = tester.widget<RotatedBox>(find.byType(RotatedBox));
      expect(rotated.quarterTurns, 1);
    });

    testWidgets('overlay is stacked over the texture', (tester) async {
      const key = Key('overlay');
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            overlay: const ColoredBox(color: Color(0x00000000), key: key),
          ),
        ),
      );
      expect(find.byKey(key), findsOneWidget);
    });
  });

  group('tap to focus', () {
    testWidgets('sends normalized focus and exposure points',
        (tester) async {
      Offset? reported;
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            doubleTapResetsZoom: false,
            onFocusPointSet: (p) => reported = p,
          ),
        ),
      );
      final rect = tester.getRect(find.byType(DuetCameraPreview));
      await tester.tapAt(rect.topLeft + const Offset(100, 50));
      await tester.pumpAndSettle();

      final captured = verify(
        () => mockPlatform.setFocusPoint(
          captureAny(),
          cameraId: any(named: 'cameraId'),
        ),
      ).captured;
      final point = captured.single as Offset?;
      expect(point, isNotNull);
      expect(point!.dx, closeTo(100 / rect.width, 0.01));
      expect(point.dy, closeTo(50 / rect.height, 0.01));
      verify(
        () => mockPlatform.setExposurePoint(
          any(),
          cameraId: any(named: 'cameraId'),
        ),
      ).called(1);
      expect(reported, isNotNull);
    });

    testWidgets('mirrored preview un-mirrors the tap x', (tester) async {
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            mirror: true,
            doubleTapResetsZoom: false,
            tapAlsoSetsExposure: false,
          ),
        ),
      );
      final rect = tester.getRect(find.byType(DuetCameraPreview));
      await tester.tapAt(rect.topLeft + Offset(rect.width * 0.25, 10));
      await tester.pumpAndSettle();

      final captured = verify(
        () => mockPlatform.setFocusPoint(
          captureAny(),
          cameraId: any(named: 'cameraId'),
        ),
      ).captured;
      expect((captured.single as Offset?)!.dx, closeTo(0.75, 0.01));
      verifyNever(
        () => mockPlatform.setExposurePoint(
          any(),
          cameraId: any(named: 'cameraId'),
        ),
      );
    });

    testWidgets('shows and fades the focus ring', (tester) async {
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            doubleTapResetsZoom: false,
          ),
        ),
      );
      await tester.tapAt(
        tester.getCenter(find.byType(DuetCameraPreview)),
      );
      final ringFinder = find.descendant(
        of: find.byType(DuetCameraPreview),
        matching: find.byType(ScaleTransition),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(ringFinder, findsOneWidget);
      // After the fade-out window the ring is gone.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(ringFinder, findsNothing);
    });
  });

  group('pinch zoom', () {
    Future<void> pinch(
      WidgetTester tester, {
      required Offset center,
      required double spread,
    }) async {
      final g1 = await tester.createGesture();
      final g2 = await tester.createGesture();
      await g1.down(center - const Offset(20, 0));
      await g2.down(center + const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 16));
      for (var i = 1; i <= 5; i++) {
        final d = 20 + (spread - 20) * i / 5;
        await g1.moveTo(center - Offset(d, 0));
        await g2.moveTo(center + Offset(d, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
    }

    testWidgets('sends the pinched zoom level', (tester) async {
      double? lastZoom;
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            enableTapToFocus: false,
            doubleTapResetsZoom: false,
            onZoomChanged: (z) => lastZoom = z,
          ),
        ),
      );
      final center = tester.getCenter(find.byType(DuetCameraPreview));
      await pinch(tester, center: center, spread: 60);

      // 20px -> 60px spread is a 3x scale.
      expect(lastZoom, isNotNull);
      expect(lastZoom, closeTo(3.0, 0.2));
      final sent = verify(
        () => mockPlatform.setZoom(
          captureAny(),
          cameraId: any(named: 'cameraId'),
        ),
      ).captured;
      expect(sent, isNotEmpty);
      expect(sent.last as double, closeTo(lastZoom!, 0.001));
    });

    testWidgets('clamps to maxZoom', (tester) async {
      double? lastZoom;
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            enableTapToFocus: false,
            doubleTapResetsZoom: false,
            maxZoom: 2,
            onZoomChanged: (z) => lastZoom = z,
          ),
        ),
      );
      final center = tester.getCenter(find.byType(DuetCameraPreview));
      await pinch(tester, center: center, spread: 100);
      expect(lastZoom, 2.0);
    });

    testWidgets('coalesces zoom sends while one is in flight',
        (tester) async {
      final completers = <Completer<void>>[];
      when(() => mockPlatform.setZoom(any(), cameraId: any(named: 'cameraId')))
          .thenAnswer((_) {
        final c = Completer<void>();
        completers.add(c);
        return c.future;
      });

      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            enableTapToFocus: false,
            doubleTapResetsZoom: false,
          ),
        ),
      );
      final center = tester.getCenter(find.byType(DuetCameraPreview));
      await pinch(tester, center: center, spread: 60);

      // The first call is blocked, so all interim values must have been
      // coalesced: strictly fewer channel calls than gesture updates, and
      // completing the backlog drains to exactly the final value.
      expect(completers.length, 1);
      completers.single.complete();
      await tester.pumpAndSettle();
      expect(completers.length, 2);
      completers.last.complete();
      await tester.pumpAndSettle();
      expect(completers.length, 2);

      final sent = verify(
        () => mockPlatform.setZoom(
          captureAny(),
          cameraId: any(named: 'cameraId'),
        ),
      ).captured;
      expect(sent.last as double, closeTo(3.0, 0.2));
    });

    testWidgets('double tap resets zoom to 1', (tester) async {
      await tester.pumpWidget(
        host(
          DuetCameraPreview(
            media: media,
            textureIds: dualIds,
            enableTapToFocus: false,
          ),
        ),
      );
      final center = tester.getCenter(find.byType(DuetCameraPreview));
      await pinch(tester, center: center, spread: 60);

      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pumpAndSettle();

      final sent = verify(
        () => mockPlatform.setZoom(
          captureAny(),
          cameraId: any(named: 'cameraId'),
        ),
      ).captured;
      expect(sent.last as double, 1.0);
    });
  });
}
