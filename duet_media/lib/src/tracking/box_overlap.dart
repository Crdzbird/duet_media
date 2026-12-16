import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectionBox;

/// Intersection over union of two normalized boxes, from 0 (apart) to 1
/// (the same box).
double boxOverlap(DuetDetectionBox a, DuetDetectionBox b) {
  final first = a.toRect;
  final second = b.toRect;
  final shared = first.intersect(second);
  if (shared.width <= 0 || shared.height <= 0) return 0;
  final sharedArea = shared.width * shared.height;
  final totalArea =
      first.width * first.height + second.width * second.height - sharedArea;
  return totalArea <= 0 ? 0 : sharedArea / totalArea;
}
