part of '../duet_capture_event.dart';

/// A photo has been captured (manual or auto).
final class PhotoCaptured extends DuetCaptureEvent {
  /// Creates a [PhotoCaptured].
  const PhotoCaptured({required this.filePath, required this.cameraId});

  /// Absolute path to the photo file.
  final String filePath;

  /// The camera that captured this photo.
  final String cameraId;

  @override
  List<Object?> get props => [filePath, cameraId];
}
