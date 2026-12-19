import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// What follows from the values of a camera.
mixin CameraValueChecks {
  /// The state of the session.
  DuetRecordingState get state;

  /// The camera in use.
  String? get activeCameraId;

  /// The cameras of the device.
  DuetDeviceCapabilities? get capabilities;

  /// The textures of the open session.
  DuetTextureIds? get textureIds;

  /// Whether two cameras are open.
  bool get isDualSession => textureIds?.isDualCamera ?? false;

  /// Whether a recording is active (running or paused).
  bool get isRecording => state is DuetRecording || state is DuetPaused;

  /// Whether an active recording is paused.
  bool get isPaused => state is DuetPaused;

  /// Whether the preview is running (recording implies previewing).
  bool get isPreviewing =>
      state is DuetPreviewing || state is DuetRecording || state is DuetPaused;

  /// The zoom range of the active camera, for sliders and pinch limits.
  /// Falls back to a fixed 1.0 when the camera does not report one.
  ({double min, double max}) get zoomRange {
    final camera = activeCamera;
    final min = camera?.minZoom ?? 1.0;
    final max = camera?.maxZoom ?? min;
    return (min: min, max: max < min ? min : max);
  }

  /// The active camera's description from [capabilities], when known.
  DuetCameraDescription? get activeCamera {
    final id = activeCameraId;
    return id == null ? null : capabilities?.cameraById(id);
  }
}
