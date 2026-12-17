import 'package:duet_media/src/controller/duet_camera_value.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Copies the values of a camera.
mixin CameraValueCopy {
  static const Object _unset = Object();

  /// Copies with the given fields replaced.
  DuetCameraValue copyWith({
    bool? isInitialized,
    Object? textureIds = _unset,
    Object? capabilities = _unset,
    Object? activeCameraId = _unset,
    DuetRecordingState? state,
    bool? isAnalyzing,
    bool? isStreaming,
    double? zoom,
    bool? torchEnabled,
    double? exposureOffset,
    bool? focusLocked,
    bool? exposureLocked,
    int? deviceRotationDegrees,
    Object? lastError = _unset,
    Object? lastInfo = _unset,
    Object? lastPhotoPath = _unset,
    Object? lastVideoPath = _unset,
    Object? lastVideo = _unset,
  }) => DuetCameraValue(
    isInitialized: isInitialized ?? _value.isInitialized,
    textureIds: textureIds == _unset
        ? _value.textureIds
        : textureIds as DuetTextureIds?,
    capabilities: capabilities == _unset
        ? _value.capabilities
        : capabilities as DuetDeviceCapabilities?,
    activeCameraId: activeCameraId == _unset
        ? _value.activeCameraId
        : activeCameraId as String?,
    state: state ?? _value.state,
    isAnalyzing: isAnalyzing ?? _value.isAnalyzing,
    isStreaming: isStreaming ?? _value.isStreaming,
    zoom: zoom ?? _value.zoom,
    torchEnabled: torchEnabled ?? _value.torchEnabled,
    exposureOffset: exposureOffset ?? _value.exposureOffset,
    focusLocked: focusLocked ?? _value.focusLocked,
    exposureLocked: exposureLocked ?? _value.exposureLocked,
    deviceRotationDegrees:
        deviceRotationDegrees ?? _value.deviceRotationDegrees,
    lastError: lastError == _unset
        ? _value.lastError
        : lastError as CaptureError?,
    lastInfo: lastInfo == _unset ? _value.lastInfo : lastInfo as CaptureInfo?,
    lastPhotoPath: lastPhotoPath == _unset
        ? _value.lastPhotoPath
        : lastPhotoPath as String?,
    lastVideoPath: lastVideoPath == _unset
        ? _value.lastVideoPath
        : lastVideoPath as String?,
    lastVideo: lastVideo == _unset
        ? _value.lastVideo
        : lastVideo as VideoFileReady?,
  );

  DuetCameraValue get _value => this as DuetCameraValue;
}
