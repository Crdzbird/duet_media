import 'package:duet_media/src/tracking/duet_tracked_detection.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectedObject, DuetDetectionBox;

part 'duet_object_entered.dart';
part 'duet_object_exited.dart';

/// Lifecycle event derived from tracking.
sealed class DuetTrackEvent {
  const DuetTrackEvent();
}
