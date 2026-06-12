import 'package:duet_media_android/duet_media_android.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DuetMediaAndroid', () {
    test('can be registered', () {
      DuetMediaAndroid.registerWith();
      expect(DuetMediaPlatform.instance, isA<DuetMediaAndroid>());
    });

    test('extends MethodChannelDuetMedia', () {
      final android = DuetMediaAndroid();
      expect(android, isA<MethodChannelDuetMedia>());
    });

    test('initial state is uninitialized', () {
      final android = DuetMediaAndroid();
      expect(android.state, isA<DuetUninitialized>());
    });
  });
}
