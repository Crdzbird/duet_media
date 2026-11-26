import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

const _captureChannel =
    'dev.flutter.pigeon.duet_media_platform_interface.DuetMediaFlutterApi'
    '.onCaptureEvent';

/// Delivers [event] through the real Pigeon decode path, as the engine
/// would.
Future<void> sendCaptureEvent(ApiCaptureEvent event) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          _captureChannel,
          DuetMediaFlutterApi.pigeonChannelCodec.encodeMessage(<Object?>[
            event,
          ]),
          (_) {},
        );
