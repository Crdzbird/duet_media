import 'package:duet_media_ios/duet_media_ios.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DuetMediaIOS', () {
    test('can be registered', () {
      DuetMediaIOS.registerWith();
      expect(DuetMediaPlatform.instance, isA<DuetMediaIOS>());
    });

    test('extends MethodChannelDuetMedia', () {
      final ios = DuetMediaIOS();
      expect(ios, isA<MethodChannelDuetMedia>());
    });

    test('initial state is uninitialized', () {
      final ios = DuetMediaIOS();
      expect(ios.state, isA<DuetUninitialized>());
    });
  });
}
