import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Reads a streamed frame.
extension StreamFrameToModel on ApiStreamFrame {
  /// This value as a model.
  DuetStreamFrame toModel() => DuetStreamFrame(
    jpegBytes: jpegBytes,
    width: width,
    height: height,
    rotationDegrees: rotationDegrees ?? 0,
    cameraId: cameraId,
    timestamp: timestampMs != null
        ? DateTime.fromMillisecondsSinceEpoch(timestampMs!)
        : null,
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    droppedFrames: droppedFrames ?? 0,
  );
}
