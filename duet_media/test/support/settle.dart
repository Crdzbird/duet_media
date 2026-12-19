import 'package:flutter_test/flutter_test.dart';

/// Builds until nothing changes, and lets a closing camera finish. Canceling a
/// subscription completes outside of the fake clock of a widget test.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }
}
