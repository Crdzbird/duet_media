import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/capture/camera_flip.dart';
import 'package:duet_media_example/capture/exposure_control.dart';
import 'package:duet_media_example/capture/photo_capture.dart';
import 'package:duet_media_example/capture/zoom_control.dart';
import 'package:duet_media_example/common/status_line.dart';

/// Photos and the controls of the camera used while filming.
final class CaptureFeatures {
  factory CaptureFeatures(DuetCameraController controller, StatusLine status) =
      CaptureFeatures._;

  CaptureFeatures._(DuetCameraController controller, StatusLine status)
    : photo = PhotoCapture(controller, status),
      zoom = ZoomControl(controller, status),
      exposure = ExposureControl(controller, status),
      flip = CameraFlip(controller, status);

  final PhotoCapture photo;
  final ZoomControl zoom;
  final ExposureControl exposure;
  final CameraFlip flip;

  void dispose() {
    photo.dispose();
    zoom.dispose();
    exposure.dispose();
    flip.dispose();
  }
}
