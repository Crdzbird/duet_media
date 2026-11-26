import 'dart:ui' show Offset;

import 'package:duet_media_platform_interface/src/method_channel_duet_media.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

export 'src/generated/duet_media_api.g.dart';
export 'src/method_channel_duet_media.dart';
export 'src/models/models.dart';

/// {@template duet_media_platform}
/// The interface that implementations of duet_media must implement.
///
/// Platform implementations should extend this class
/// rather than implement it as `DuetMedia`.
/// {@endtemplate}
abstract class DuetMediaPlatform extends PlatformInterface {
  /// {@macro duet_media_platform}
  DuetMediaPlatform() : super(token: _token);

  static final Object _token = Object();

  static DuetMediaPlatform _instance = MethodChannelDuetMedia();

  /// The default instance of [DuetMediaPlatform] to use.
  ///
  /// Defaults to [MethodChannelDuetMedia].
  static DuetMediaPlatform get instance => _instance;

  /// Platform-specific plugins should set this with their own
  /// platform-specific class that extends [DuetMediaPlatform] when they
  /// register themselves.
  static set instance(DuetMediaPlatform instance) {
    PlatformInterface.verify(instance, _token);
    _instance = instance;
  }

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
  Future<DuetTextureIds> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
  });

  /// Starts the camera preview, emitting frames to the registered textures.
  Future<void> startPreview();

  /// Rolling analysis-path measurements per analyzing camera (empty while
  /// no frame analysis runs). Cheap lock-free snapshots — poll at ~1 Hz
  /// for perf overlays or benchmarking.
  Future<List<DuetCameraPerfStats>> getPerfStats() {
    throw UnimplementedError('getPerfStats() has not been implemented.');
  }

  /// Switches a single-camera session to [cameraId] in place — the texture
  /// and preview survive, so the UI never goes black and no re-initialize
  /// is needed. Frame analysis and streaming are stopped (their
  /// configuration is lens-specific); restart them after the switch.
  /// Rejected with `unsupported` while recording and in dual mode, and
  /// with `no_camera` for an unknown id.
  Future<void> switchCamera(String cameraId) {
    throw UnimplementedError('switchCamera() has not been implemented.');
  }

  /// Starts recording video to file(s).
  ///
  /// If [outputDirectory] is provided, files are saved there. Otherwise
  /// the platform's default temporary directory is used.
  ///
  /// [videoBitrate] is bits/second (null = platform default). When
  /// [maxDuration] is set, recording stops automatically after that long,
  /// emitting the usual file-ready events. [audioEnabled] false records
  /// video-only; otherwise every file carries the microphone sound (both
  /// files in dual mode), as `VideoFileReady.hasAudio` reports.
  Future<void> startRecording({
    String? outputDirectory,
    int? videoBitrate,
    Duration? maxDuration,
    bool audioEnabled = true,
    DuetVideoCodec codec = DuetVideoCodec.h264,
    DuetRecordingEngine engine = DuetRecordingEngine.mediaRecorder,
    double? timelapseSpeed,
    DuetCompositeConfig? composite,
    DuetBackgroundRecording? background,
  });

  /// Pauses the current recording.
  Future<void> pauseRecording();

  /// Resumes a paused recording.
  Future<void> resumeRecording();

  /// Stops recording. Emits [VideoFileReady] events on
  /// [captureEventStream] with the file path(s).
  Future<void> stopRecording();

  /// Stops the camera preview.
  Future<void> stopPreview();

  /// Releases all resources. Must call [initialize] again to reuse.
  Future<void> dispose();

  /// Takes a single photo on demand.
  ///
  /// In dual-camera mode, [cameraId] specifies which camera to use.
  /// If omitted in dual mode, captures from the primary (back) camera.
  ///
  /// [jpegQuality] is 1–100 (null = platform default).
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  });

  /// Starts automatic photo capture with the given [config].
  ///
  /// Photos are emitted as [PhotoCaptured] events on
  /// [captureEventStream]. Only one auto-capture session is active
  /// at a time — calling this replaces any prior configuration.
  Future<void> startAutoCapture(DuetPhotoCaptureConfig config);

  /// Stops the current automatic photo capture session.
  Future<void> stopAutoCapture();

  /// Starts native-side frame analysis (motion + optional human detection).
  ///
  /// Results are delivered on [analysisStream] without sending pixel
  /// data across the platform channel — detection runs entirely in
  /// native code on the camera thread. See [DuetFrameAnalysisConfig] for
  /// the available knobs and their defaults.
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]);

  /// Stops native-side frame analysis.
  Future<void> stopFrameAnalysis();

  /// Copies a finished capture (photo or video) into the device gallery
  /// and returns the platform's gallery identifier.
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  }) {
    throw UnimplementedError('saveToGallery() has not been implemented.');
  }

  /// Hot-swaps the object-detection model on every active analyzer
  /// without restarting analysis.
  ///
  /// Newer method with a non-breaking default so existing platform
  /// implementations keep compiling.
  Future<void> setDetectionModel(String modelPath) {
    throw UnimplementedError('setDetectionModel() has not been implemented.');
  }

  /// Starts streaming JPEG frames to [streamFrameStream], independent of
  /// detection. Replaces any active stream configuration.
  ///
  /// With the default config ([DuetStreamConfig.duration] null) the
  /// stream runs until `stopStreaming`; set a duration to auto-stop.
  Future<void> startStreaming([DuetStreamConfig config]);

  /// Stops frame streaming (manual or detection-triggered).
  Future<void> stopStreaming();

  /// Turns the torch on or off.
  ///
  /// [cameraId] selects the camera in dual mode (null = the camera that
  /// has a torch, typically back). Emits a [CaptureError] event if the
  /// camera has no flash unit.
  Future<void> setTorch(bool enabled, {String? cameraId});

  /// Sets the zoom level, clamped to the camera's supported range.
  ///
  /// A non-null [ramp] animates to the target over that duration instead
  /// of jumping (the future resolves when the ramp has started).
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp});

  /// Sets the auto-focus/metering point in normalized preview coordinates
  /// (0.0–1.0, x right, y down, relative to the upright preview).
  ///
  /// A null [point] resets to continuous auto-focus. [cameraId] selects
  /// the camera in dual mode (null = primary).
  Future<void> setFocusPoint(Offset? point, {String? cameraId});

  /// Sets the auto-exposure metering point (same coordinate contract as
  /// [setFocusPoint]). A null [point] resets to default metering.
  Future<void> setExposurePoint(Offset? point, {String? cameraId});

  /// Sets the exposure-compensation offset in EV stops, clamped (and on
  /// Android quantized to the step) to the camera's supported range —
  /// see [DuetCameraDescription.minExposureOffset] /
  /// [DuetCameraDescription.maxExposureOffset]. 0.0 resets.
  Future<void> setExposureOffset(double offset, {String? cameraId}) {
    throw UnimplementedError(
      'setExposureOffset() has not been implemented.',
    );
  }

  /// Locks or releases the focus at its current lens position.
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId}) {
    throw UnimplementedError('setFocusMode() has not been implemented.');
  }

  /// Locks or releases the auto-exposure at its current values.
  Future<void> setExposureMode(DuetExposureMode mode, {String? cameraId}) {
    throw UnimplementedError('setExposureMode() has not been implemented.');
  }

  /// Stream of capture events from the native session.
  Stream<DuetCaptureEvent> get captureEventStream;

  /// Stream of frame analysis results (motion/human detection).
  Stream<DuetAnalysisResult> get analysisStream;

  /// Suspends or resumes analysis without unloading the model.
  Future<void> setAnalysisSuspended({required bool suspended});

  /// Stream of JPEG frames emitted while streaming is active.
  Stream<DuetStreamFrame> get streamFrameStream;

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
  int? get deviceRotation => null;

  /// The current recording state.
  DuetRecordingState get state;

  /// Stream of lifecycle-state changes, emitted whenever [state] changes
  /// (native state events, command successes, and failures alike).
  Stream<DuetRecordingState> get stateStream;
}
