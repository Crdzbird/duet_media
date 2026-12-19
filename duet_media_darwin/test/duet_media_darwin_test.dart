import 'package:duet_media_darwin/duet_media_darwin.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DuetMediaDarwin', () {
    test('can be registered', () {
      DuetMediaDarwin.registerWith();
      expect(DuetMediaPlatform.instance, isA<DuetMediaDarwin>());
    });

    test('extends MethodChannelDuetMedia', () {
      final darwin = DuetMediaDarwin();
      expect(darwin, isA<MethodChannelDuetMedia>());
    });

    test('initial state is uninitialized', () {
      final darwin = DuetMediaDarwin();
      expect(darwin.state, isA<DuetUninitialized>());
    });
  });
}
