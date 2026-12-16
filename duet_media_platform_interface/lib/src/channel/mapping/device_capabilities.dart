import 'package:duet_media_platform_interface/src/channel/mapping/camera_description.dart';
import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Reads the capabilities of the device.
///
/// A host older than a field leaves it out. Object detection then counts as
/// missing, and the number of concurrent cameras comes from what the old
/// format could say: two for a dual device, and one for any other.
extension DeviceCapabilitiesToModel on ApiDeviceCapabilities {
  /// This value as a model.
  DuetDeviceCapabilities toModel() => DuetDeviceCapabilities(
    supportsDualCamera: supportsDualCamera,
    maxSingleResolution: DuetResolutionPreset.values.byName(
      maxSingleResolution.name,
    ),
    maxDualResolution: maxDualResolution != null
        ? DuetResolutionPreset.values.byName(maxDualResolution!.name)
        : null,
    cameras: cameras.map((c) => c.toModel()).toList(),
    supportsObjectDetection: supportsObjectDetection ?? false,
    maxConcurrentCameras: maxConcurrentCameras ?? (supportsDualCamera ? 2 : 1),
    concurrentCameraSets: [
      for (final set
          in concurrentCameraSets ?? const <ApiConcurrentCameraSet>[])
        set.cameraIds,
    ],
  );
}
