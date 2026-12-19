import 'package:duet_media/src/extensions/duet_camera_orientation.dart';
import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media/src/widgets/preview_camera_target.dart';
import 'package:duet_media/src/widgets/sensor_texture.dart';

/// What a [DuetCameraPreview] shows and where its gestures go, worked out
/// from its parameters.
extension PreviewSource on DuetCameraPreview {
  bool get _isPrimary => camera == DuetPreviewCamera.primary;

  /// The texture to render, or null when the secondary camera is asked for
  /// in a single-camera session.
  int? get textureId => _isPrimary ? textureIds.primary : textureIds.secondary;

  /// Width over height of the displayed image.
  ///
  /// It counts with the rotation that is applied, not with the orientation of
  /// the sensor, because the two differ when the display is turned.
  double get aspectRatio {
    final width = _isPrimary
        ? textureIds.primaryWidth
        : textureIds.secondaryWidth;
    final height = _isPrimary
        ? textureIds.primaryHeight
        : textureIds.secondaryHeight;
    if (width <= 0 || height <= 0) return 16 / 9;
    return quarterTurns.isOdd ? height / width : width / height;
  }

  /// Clockwise quarter turns to apply to the texture.
  int get quarterTurns => ((rotationDegrees ?? _orientation) ~/ 90) % 4;

  int get _orientation => _isPrimary
      ? textureIds.primaryOrientation
      : textureIds.secondaryOrientation;

  /// What Flutter already did to the texture, or null when that is nothing.
  AppliedTransform? get appliedTransform {
    if (!textureIds.texturesAreUpright) return null;
    final value = controller?.value;
    final shown = _isPrimary
        ? value?.activeCamera
        : value?.capabilities?.frontCamera;
    return (
      quarterTurns: (shown?.sensorOrientation ?? _orientation) ~/ 90,
      mirrored: shown?.isFrontFacing ?? mirror,
    );
  }

  /// The camera the gestures drive.
  PreviewCameraTarget get target => PreviewCameraTarget(
    media: controller?.media ?? media,
    controller: controller,
    cameraId: cameraId,
  );

  /// Whether the gestures of [other] go to the same camera.
  bool drivesSameCameraAs(DuetCameraPreview other) =>
      cameraId == other.cameraId &&
      controller == other.controller &&
      media == other.media;
}
