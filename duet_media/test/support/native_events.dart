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

/// Delivers a lifecycle state change, as the native session reports it.
Future<void> sendState(String stateName) => sendNativeEvent(
  'onCaptureEvent',
  ApiCaptureEvent(type: 'stateChanged', stateName: stateName),
);

/// Delivers a captured-photo event.
Future<void> sendPhoto(String path, String cameraId) => sendNativeEvent(
  'onCaptureEvent',
  ApiCaptureEvent(type: 'photoCaptured', filePath: path, cameraId: cameraId),
);

/// Delivers an analysis result in which class 0 (person) was detected.
Future<void> sendPersonDetection(String cameraId, {double score = 0.8}) =>
    sendNativeEvent(
      'onAnalysisResult',
      ApiAnalysisResult(
        motionDetected: true,
        changePercentage: 0.2,
        humanDetected: false,
        humanConfidence: 0,
        objectDetected: true,
        objectClassId: 0,
        objectScore: score,
        cameraId: cameraId,
      ),
    );
