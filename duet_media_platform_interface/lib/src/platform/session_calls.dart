import 'package:duet_media_platform_interface/src/models/models.dart';

/// The session of a platform: its cameras, its life cycle and its state.
abstract interface class SessionCalls {
  /// Queries the device for camera capabilities including dual-camera
  /// support and available resolutions.
  Future<DuetDeviceCapabilities> queryDeviceCapabilities();

  /// Initializes the camera session with the given [mode] and resolution.
  ///
  /// Returns [DuetTextureIds] containing Flutter texture IDs for rendering
  /// the camera preview via `Texture` widgets.
  ///
  /// For [SingleCameraMode], only [primaryResolution] is used.
  /// For [DualCameraMode], [secondaryResolution] defaults to
  /// [primaryResolution] if not provided.
  ///
  /// With [audioEnabled] false, the session never uses the microphone: nobody
  /// is asked for it, and every recording is silent.
  Future<DuetTextureIds> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
    bool audioEnabled = true,
  });

  /// Starts the camera preview, emitting frames to the registered textures.
  Future<void> startPreview();

  /// Switches a single-camera session to [cameraId] in place - the texture
  /// and preview survive, so the UI never goes black and no re-initialize
  /// is needed. Frame analysis and streaming are stopped (their
  /// configuration is lens-specific); restart them after the switch.
  /// Rejected with `unsupported` while recording and in dual mode, and
  /// with `no_camera` for an unknown id.
  Future<void> switchCamera(String cameraId);

  /// Stops the camera preview.
  Future<void> stopPreview();

  /// Releases all resources. Must call [initialize] again to reuse.
  Future<void> dispose();

  /// The current recording state.
  DuetRecordingState get state;

  /// Stream of lifecycle-state changes, emitted whenever [state] changes
  /// (native state events, command successes, and failures alike).
  Stream<DuetRecordingState> get stateStream;

  /// Stream of capture events from the native session.
  Stream<DuetCaptureEvent> get captureEventStream;

  /// Stream of display-rotation changes in degrees (0/90/180/270), emitted
  /// on device rotation and once at startup. Combine with each camera's
  /// sensor orientation to keep previews upright:
  /// back camera: `(sensorOrientation - rotation + 360) % 360`,
  /// front camera: `(sensorOrientation + rotation) % 360` (then mirrored).
  Stream<int> get deviceRotationStream;

  /// The most recent display rotation in degrees (0/90/180/270), or null
  /// when the platform has not reported one yet. Lets consumers that
  /// subscribe to [deviceRotationStream] after initialization (the natural
  /// widget build order) read the current value instead of missing the
  /// one-shot startup event.
  int? get deviceRotation;
}
