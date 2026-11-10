import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

const _flutterApi =
    'dev.flutter.pigeon.duet_media_platform_interface.DuetMediaFlutterApi';

/// Delivers a native-to-Dart Pigeon message exactly as the engine would,
/// so the full decode path of the real platform implementation runs.
Future<void> sendNativeEvent(String method, Object payload) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          '$_flutterApi.$method',
          DuetMediaFlutterApi.pigeonChannelCodec.encodeMessage(<Object?>[
            payload,
          ]),
          (_) {},
        );

/// Delivers a finished-recording event for [cameraId].
Future<void> sendVideoFile(String path, String cameraId) => sendNativeEvent(
  'onCaptureEvent',
  ApiCaptureEvent(type: 'videoFileReady', filePath: path, cameraId: cameraId),
);

/// Delivers an error event with [code].
Future<void> sendCaptureError(String code) => sendNativeEvent(
  'onCaptureEvent',
  ApiCaptureEvent(type: 'error', message: code, code: code),
);
