import 'dart:typed_data';

/// A single streamed camera frame, JPEG-compressed on the native side.
///
/// Not value-comparable (frames carry large pixel payloads); treat each
/// instance as a unique event.
final class DuetStreamFrame {
  /// Creates a [DuetStreamFrame].
  const DuetStreamFrame({
    required this.jpegBytes,
    required this.width,
    required this.height,
    this.rotationDegrees = 0,
    this.cameraId,
    this.timestamp,
    this.sourceWidth,
    this.sourceHeight,
    this.droppedFrames = 0,
  });

  /// JPEG-encoded frame, ready for `Image.memory` or network upload.
  final Uint8List jpegBytes;

  /// Width of the encoded image (after any downscale).
  final int width;

  /// Height of the encoded image (after any downscale).
  final int height;

  /// Clockwise rotation that shows this frame upright (0/90/180/270). It
  /// includes how the screen was turned when the frame was sent.
  final int rotationDegrees;

  /// Source camera id (relevant in dual mode).
  final String? cameraId;

  /// Capture time, if reported by the platform.
  final DateTime? timestamp;

  /// Width of the camera output this frame was cut from, before the crop
  /// and scale. Null when the platform does not report it.
  final int? sourceWidth;

  /// Height of the camera output this frame was cut from, before the crop
  /// and scale. Null when the platform does not report it.
  final int? sourceHeight;

  /// Frames this stream dropped since it started because the encoder was
  /// still busy (latest wins: an older waiting frame is replaced, never
  /// queued). Zero when the platform does not report it.
  final int droppedFrames;
}
