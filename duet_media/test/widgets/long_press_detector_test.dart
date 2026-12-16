import 'package:duet_media/src/widgets/long_press_detector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const pressed = Offset(10, 20);
  const down = PointerDownEvent(position: pressed);
  const up = PointerUpEvent(position: pressed);
  final wait = kLongPressTimeout + const Duration(milliseconds: 1);

  late List<Offset> presses;
  late LongPressDetector detector;

  setUp(() {
    presses = [];
    detector = LongPressDetector(onLongPress: presses.add);
  });

  testWidgets('a held finger is a long-press and owns one tap', (tester) async {
    detector.onPointerDown(down, isEnabled: true);
    await tester.pump(wait);
    detector.onPointerEnd(up);

    expect(presses, [pressed]);
    expect(detector.claimTap(), isTrue);
    expect(detector.claimTap(), isFalse);
  });

  testWidgets('a second finger ends the press', (tester) async {
    detector
      ..onPointerDown(down, isEnabled: true)
      ..onPointerDown(down, isEnabled: true);
    await tester.pump(wait);

    expect(presses, isEmpty);
    expect(detector.claimTap(), isFalse);
  });

  testWidgets('a new press forgets a tap that never came', (tester) async {
    detector.onPointerDown(down, isEnabled: true);
    await tester.pump(wait);
    detector
      ..onPointerEnd(up)
      ..onPointerDown(down, isEnabled: true)
      ..onPointerEnd(up);

    expect(detector.claimTap(), isFalse);
  });

  testWidgets('nothing is detected while disabled', (tester) async {
    detector.onPointerDown(down, isEnabled: false);
    await tester.pump(wait);

    expect(presses, isEmpty);
  });
}
