import 'package:duet_media_platform_interface/src/method_channel_duet_media.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';
import 'package:duet_media_platform_interface/src/platform/analysis_calls.dart';
import 'package:duet_media_platform_interface/src/platform/control_calls.dart';
import 'package:duet_media_platform_interface/src/platform/photo_calls.dart';
import 'package:duet_media_platform_interface/src/platform/recording_calls.dart';
import 'package:duet_media_platform_interface/src/platform/session_calls.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// {@template duet_media_platform}
/// The interface that implementations of duet_media must implement.
///
/// Platform implementations should extend this class
/// rather than implement it as `DuetMedia`. A call that was added after the
/// first version has a default that throws, so an older implementation still
/// compiles.
/// {@endtemplate}
abstract class DuetMediaPlatform extends PlatformInterface
    implements
        SessionCalls,
        RecordingCalls,
        PhotoCalls,
        AnalysisCalls,
        ControlCalls {
  /// {@macro duet_media_platform}
  DuetMediaPlatform() : super(token: _token);

  static final Object _token = Object();

  static DuetMediaPlatform _instance = MethodChannelDuetMedia();

  /// The default instance of [DuetMediaPlatform] to use.
  ///
  /// Defaults to [MethodChannelDuetMedia].
  static DuetMediaPlatform get instance => _instance;

  /// Platform-specific plugins should set this with their own
  /// platform-specific class that extends [DuetMediaPlatform] when they
  /// register themselves.
  static set instance(DuetMediaPlatform instance) {
    PlatformInterface.verify(instance, _token);
    _instance = instance;
  }

  @override
  Future<List<DuetCameraPerfStats>> getPerfStats() => _missing('getPerfStats');

  @override
  Future<void> switchCamera(String cameraId) => _missing('switchCamera');

  @override
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  }) => _missing('saveToGallery');

  @override
  Future<void> setDetectionModel(String modelPath) =>
      _missing('setDetectionModel');

  @override
  Future<void> setExposureOffset(double offset, {String? cameraId}) =>
      _missing('setExposureOffset');

  @override
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId}) =>
      _missing('setFocusMode');

  @override
  Future<void> setExposureMode(DuetExposureMode mode, {String? cameraId}) =>
      _missing('setExposureMode');

  @override
  int? get deviceRotation => null;

  static Never _missing(String name) =>
      throw UnimplementedError('$name() has not been implemented.');
}
