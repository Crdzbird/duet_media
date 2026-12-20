import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// What a session was opened with, to open the same one again.
typedef SessionRequest = ({
  DuetCameraMode mode,
  DuetResolutionConfig? primaryResolution,
  DuetResolutionConfig? secondaryResolution,
  bool previewEnabled,
  bool audioEnabled,
});
