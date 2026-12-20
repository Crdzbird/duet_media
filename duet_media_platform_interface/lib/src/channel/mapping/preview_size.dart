import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Reads a `previewSize` event.
extension PreviewSizeToModel on ApiCaptureEvent {
  /// The notice with the size in [message], such as `640x480`, or null when
  /// there is none to read.
  CaptureInfo? toPreviewSize() {
    final sides = message?.split('x').map(int.tryParse).toList();
    if (sides case [final int width, final int height]) {
      return CaptureInfo(
        message: 'The preview is ${width}x$height now',
        cameraId: cameraId,
        previewSize: (width: width, height: height),
      );
    }
    return null;
  }
}
