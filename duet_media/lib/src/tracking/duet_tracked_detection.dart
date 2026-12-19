import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;

/// A detection with a stable identity across frames.
class DuetTrackedDetection {
  /// Creates a tracked detection.
  const DuetTrackedDetection({required this.box, required this.trackId});

  /// The underlying detection for the current frame.
  final DuetDetectionBox box;

  /// Stable id: the same physical object keeps it while the tracker can
  /// match it by overlap and class. Ids are never reused.
  final int trackId;
}
