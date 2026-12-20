import 'package:duet_media/src/media/media_streams.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Opens, previews, switches and closes the cameras.
abstract class MediaSession extends MediaStreams {
  /// Queries the device for camera capabilities.
  ///
  /// Call this before [initialize] to discover available cameras
  /// and whether dual-camera is supported.
  Future<DuetDeviceCapabilities> queryDeviceCapabilities() =>
      platform.queryDeviceCapabilities();

  /// Initializes the camera session.
  ///
  /// For single-camera, pass [SingleCameraMode]:
  /// ```dart
  /// await media.initialize(
  ///   mode: SingleCameraMode(cameraId: camera.id),
  /// );
  /// ```
  ///
  /// For dual-camera, pass [DualCameraMode]:
  /// ```dart
  /// await media.initialize(
  ///   mode: DualCameraMode(
  ///     frontCameraId: front.id,
  ///     backCameraId: back.id,
  ///   ),
  ///   primaryResolution: DuetResolutionConfig(
  ///     preset: DuetResolutionPreset.hd720,
  ///   ),
  /// );
  /// ```
  ///
  /// Returns [DuetTextureIds] for use with `Texture` widgets.
  /// Set [previewEnabled] false for an analysis-only session: the camera
  /// stops producing preview frames entirely, leaving only the analysis
  /// stream, which is the cheapest way to run background detection with
  /// no UI. The texture id is still returned but stays black - do not
  /// render it. Android single-camera only; iOS feeds preview and
  /// analysis from one output, so the flag has no effect there.
  ///
  /// Set [audioEnabled] false for an app without sound: nobody is asked for
  /// the microphone, and every recording of the session is silent.
  Future<DuetTextureIds> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
    bool audioEnabled = true,
  }) => platform.initialize(
    mode: mode,
    primaryResolution: primaryResolution,
    secondaryResolution: secondaryResolution,
    previewEnabled: previewEnabled,
    audioEnabled: audioEnabled,
  );

  /// Starts the camera preview.
  Future<void> startPreview() => platform.startPreview();

  /// Stops the camera preview.
  Future<void> stopPreview() => platform.stopPreview();

  /// Switches a single-camera session to [cameraId] in place - the texture
  /// and preview survive, so no re-initialize and no black frame. Frame
  /// analysis and streaming are stopped (their configuration is
  /// lens-specific); restart them after the switch. Throws `unsupported`
  /// while recording and in dual mode, `no_camera` for an unknown id.
  ///
  /// The returned future completes only once the NEW camera's frames are
  /// flowing into the texture, so it is safe to swap mirror/rotation UI
  /// transforms in response. The frame source and the transform still
  /// cannot change in the same instant - briefly veil the preview across
  /// the await (fade to black, lift one frame after rebuilding) for a
  /// seamless flip.
  Future<void> switchCamera(String cameraId) => platform.switchCamera(cameraId);

  /// Releases all resources. Call [initialize] to reuse.
  Future<void> dispose() => platform.dispose();
}
