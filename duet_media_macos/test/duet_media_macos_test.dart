import 'package:duet_media_macos/duet_media_macos.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DuetMediaMacOS', () {
    test('can be registered', () {
      DuetMediaMacOS.registerWith();
      expect(DuetMediaPlatform.instance, isA<DuetMediaMacOS>());
    });

    test('extends MethodChannelDuetMedia', () {
      final macos = DuetMediaMacOS();
      expect(macos, isA<MethodChannelDuetMedia>());
    });

    test('initial state is uninitialized', () {
      final macos = DuetMediaMacOS();
      expect(macos.state, isA<DuetUninitialized>());
    });
  });
}
