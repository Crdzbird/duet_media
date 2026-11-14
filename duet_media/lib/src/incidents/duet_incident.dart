import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectedObject;
import 'package:flutter/foundation.dart' show immutable;

/// One detection episode: everything that was seen and captured from the
/// first detection until the scene went quiet again.
///
/// Produced by `DuetIncidentRecorder`. It is the unit a monitoring app
/// stores and lists: "a person at the back camera for 14 seconds, two
/// photos and one clip".
@immutable
final class DuetIncident {
  /// Creates an incident.
  const factory DuetIncident({
    required DateTime startedAt,
    required DateTime endedAt,
    required Set<DuetDetectedObject> objects,
    required Set<String> cameraIds,
    required double peakScore,
    required List<String> photoPaths,
    required List<String> videoPaths,
  }) = DuetIncident._;

  const DuetIncident._({
    required this.startedAt,
    required this.endedAt,
    required this.objects,
    required this.cameraIds,
    required this.peakScore,
    required this.photoPaths,
    required this.videoPaths,
  });

  /// When the first detection of the episode arrived.
  final DateTime startedAt;

  /// When the last detection of the episode arrived.
  final DateTime endedAt;

  /// Every category that won a detection during the episode.
  final Set<DuetDetectedObject> objects;

  /// The cameras that detected something.
  final Set<String> cameraIds;

  /// The highest detection score seen (0.0 to 1.0).
  final double peakScore;

  /// Photos captured while the incident was open, in arrival order.
  final List<String> photoPaths;

  /// Recordings finalized while the incident was open, in arrival order.
  final List<String> videoPaths;

  /// Time between the first and the last detection.
  Duration get duration => endedAt.difference(startedAt);

  /// Whether any photo or recording belongs to this incident.
  bool get hasMedia => photoPaths.isNotEmpty || videoPaths.isNotEmpty;
}
