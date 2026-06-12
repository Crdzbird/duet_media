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
  });

  /// JPEG-encoded frame, ready for `Image.memory` or network upload.
  final Uint8List jpegBytes;

  /// Width of the encoded image (after any downscale).
  final int width;

  /// Height of the encoded image (after any downscale).
  final int height;

  /// Clockwise rotation to apply for upright display (0/90/180/270).
  final int rotationDegrees;

  /// Source camera id (relevant in dual mode).
  final String? cameraId;

  /// Capture time, if reported by the platform.
  final DateTime? timestamp;
}
