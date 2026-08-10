/// Dual-camera video capture with on-device detection — everything this
/// package offers.
///
/// This is the union of the package's two focused libraries, and stays
/// the right import when you use both halves or simply do not want to
/// think about it:
///
/// - `package:duet_media/camera.dart` — preview, photos, recording,
///   camera controls.
/// - `package:duet_media/detection.dart` — frame analysis, power
///   profiles, tracking, zones, overlays.
library;

export 'camera.dart';
export 'detection.dart';
