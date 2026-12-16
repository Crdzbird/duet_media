import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Reads a camera of the device.
extension CameraDescriptionToModel on ApiCameraDescription {
  /// This value as a model.
  DuetCameraDescription toModel() => DuetCameraDescription(
    id: id,
    lensDirection: DuetLensDirection.values.byName(lensDirection.name),
    sensorOrientation: sensorOrientation,
    minZoom: minZoom,
    maxZoom: maxZoom,
    minExposureOffset: minExposureOffset,
    maxExposureOffset: maxExposureOffset,
    exposureOffsetStep: exposureOffsetStep,
    hasFlash: hasFlash,
    maxFps: maxFps,
    maxHighSpeedFps: maxHighSpeedFps,
    physicalCameraIds: physicalCameraIds ?? const [],
  );
}
