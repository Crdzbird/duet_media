import 'dart:async';
import 'dart:ui' show Offset;

import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Public API for the duet_media plugin.
///
/// Provides single-camera (default) and dual-camera (opt-in) video
/// capture with photo capture support during recording.
///
/// ```dart
/// final media = DuetMedia();
/// final caps = await media.queryDeviceCapabilities();
/// final cameras = caps.cameras;
/// final back = cameras.firstWhere(
///   (c) => c.lensDirection == DuetLensDirection.back,
/// );
///
/// final textures = await media.initialize(
///   mode: SingleCameraMode(cameraId: back.id),
/// );
/// await media.startPreview();
/// // Use Texture(textureId: textures.primary) in your widget tree
/// ```
class DuetMedia {
  /// Creates a [DuetMedia] instance.
  ///
  /// Optionally inject a [platform] for testing.
  DuetMedia({DuetMediaPlatform? platform})
    : _platform = platform ?? DuetMediaPlatform.instance;

  final DuetMediaPlatform _platform;

  /// The current recording state.
  DuetRecordingState get state => _platform.state;

  /// Stream of lifecycle-state changes, emitted whenever [state] changes
  /// — whether from native state events, command successes, or failures.
  Stream<DuetRecordingState> get stateStream => _platform.stateStream;

  /// Stream of capture events from the native session.
  ///
  /// Emits [VideoFileReady], [PhotoCaptured], [StateChanged], and
  /// [CaptureError] events.
  Stream<DuetCaptureEvent> get captureEventStream =>
      _platform.captureEventStream;

  /// Finished recordings only — the common case, without the
  /// `where`/`cast` dance over [captureEventStream].
  ///
  /// ```dart
  /// media.videoFileStream.listen((v) => gallery.add(v.filePath));
  /// ```
  Stream<VideoFileReady> get videoFileStream =>
      captureEventStream.where((e) => e is VideoFileReady).cast();

  /// Captured photos only.
  Stream<PhotoCaptured> get photoStream =>
      captureEventStream.where((e) => e is PhotoCaptured).cast();

  /// Errors only. Worth listening to even in a prototype: camera loss,
  /// permission and thermal shutdowns all arrive here.
  Stream<CaptureError> get errorStream =>
      captureEventStream.where((e) => e is CaptureError).cast();

  /// Informational events (thermal degradation, quality downgrades,
  /// background finalization) — never fatal.
  Stream<CaptureInfo> get infoStream =>
      captureEventStream.where((e) => e is CaptureInfo).cast();

  /// Cameras lost or refused, with a typed [CameraUnavailable.reason]:
  /// evicted by another client (face unlock, another camera app),
  /// refused by policy while the app is covered, interrupted, or failed.
  /// Also on [errorStream], as a [CaptureError].
  ///
  /// ```dart
  /// media.cameraUnavailableStream.listen((e) => showCameraOff(e.reason));
  /// ```
  Stream<CameraUnavailable> get cameraUnavailableStream =>
      captureEventStream.where((e) => e is CameraUnavailable).cast();

  /// Cameras lost to another client that are free again: the moment to
  /// reopen with `startPreview`. Also on [infoStream], as a
  /// [CaptureInfo].
  Stream<CameraAvailable> get cameraAvailableStream =>
      captureEventStream.where((e) => e is CameraAvailable).cast();

  /// Detections only: analysis results where the model actually matched
  /// something, so a UI does not have to filter empty frames itself.
  Stream<DuetAnalysisResult> get detectionStream =>
      analysisStream.where((r) => r.objectDetected);

  /// Queries the device for camera capabilities.
  ///
  /// Call this before [initialize] to discover available cameras
  /// and whether dual-camera is supported.
  Future<DuetDeviceCapabilities> queryDeviceCapabilities() =>
      _platform.queryDeviceCapabilities();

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
  /// no UI. The texture id is still returned but stays black — do not
  /// render it. Android single-camera only; iOS feeds preview and
  /// analysis from one output, so the flag has no effect there.
  Future<DuetTextureIds> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
  }) => _platform.initialize(
    mode: mode,
    primaryResolution: primaryResolution,
    secondaryResolution: secondaryResolution,
    previewEnabled: previewEnabled,
  );

  /// Starts the camera preview.
  Future<void> startPreview() => _platform.startPreview();

  /// Switches a single-camera session to [cameraId] in place — the texture
  /// and preview survive, so no re-initialize and no black frame. Frame
  /// analysis and streaming are stopped (their configuration is
  /// lens-specific); restart them after the switch. Throws `unsupported`
  /// while recording and in dual mode, `no_camera` for an unknown id.
  ///
  /// The returned future completes only once the NEW camera's frames are
  /// flowing into the texture, so it is safe to swap mirror/rotation UI
  /// transforms in response. The frame source and the transform still
  /// cannot change in the same instant — briefly veil the preview across
  /// the await (fade to black, lift one frame after rebuilding) for a
  /// seamless flip.
  Future<void> switchCamera(String cameraId) =>
      _platform.switchCamera(cameraId);

  /// Rolling analysis-path measurements per analyzing camera (empty while
  /// no frame analysis runs): analyzed/dropped frame counters, analyzed
  /// fps, and per-stage costs. Poll at ~1 Hz for a perf overlay or
  /// benchmarking — the counters are lock-free and always on.
  Future<List<DuetCameraPerfStats>> getPerfStats() => _platform.getPerfStats();

  /// Starts recording video to file(s).
  ///
  /// [videoBitrate] is bits/second (null = platform default). When
  /// [maxDuration] is set, recording stops automatically after that long.
  /// Every file carries the microphone sound, both files of a dual
  /// recording included, and [VideoFileReady.hasAudio] reports it. Pass
  /// [audioEnabled] false to record video-only.
  /// [composite] (dual mode, Android) records BOTH cameras into one
  /// composited file — picture-in-picture or side-by-side — via the
  /// MediaCodec engine, sound included. One `videoFileReady` fires for the
  /// single output. iOS rejects with `unsupported` until the Metal
  /// compositor lands.
  ///
  /// [timelapseSpeed] (>= 1.0) records a timelapse: playback runs that
  /// many times faster than wall time (8.0 turns 8 minutes of capture
  /// into a 1-minute clip). Timelapse recordings are video-only —
  /// [audioEnabled] is ignored. Null records in real time.
  ///
  /// [background] (Android) keeps recording while the app is
  /// backgrounded, via a foreground service with an ongoing
  /// notification; the host app must declare the foreground-service
  /// permissions (see the README). Without it, backgrounding ends the
  /// recording — Android denies camera access to background apps. iOS
  /// ignores it and finalizes the clip on backgrounding instead.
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
  }) => _platform.startRecording(
    outputDirectory: outputDirectory,
    videoBitrate: videoBitrate,
    maxDuration: maxDuration,
    audioEnabled: audioEnabled,
    codec: codec,
    engine: engine,
    timelapseSpeed: timelapseSpeed,
    composite: composite,
    background: background,
  );

  /// Stops recording and completes with the finished file.
  ///
  /// [stopRecording] returns as soon as the platform accepts the stop;
  /// the file itself arrives later on [captureEventStream], because
  /// finalizing a container takes time. This waits for that event, which
  /// is what callers who want the path almost always need:
  ///
  /// ```dart
  /// final video = await media.stopRecordingAndAwaitFile();
  /// await media.saveToGallery(video.filePath);
  /// ```
  ///
  /// The listener is attached before the stop is sent, because the event
  /// can land before the stop call returns.
  ///
  /// Throws [TimeoutException] if no file arrives within [timeout] (a
  /// recording that produced nothing playable never emits one), and
  /// rethrows whatever [stopRecording] throws. A dual-camera recording
  /// that is not composited produces one file per camera; this returns
  /// whichever finishes first, so use [stopRecordingAndAwaitFiles] there.
  Future<VideoFileReady> stopRecordingAndAwaitFile({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final files = await stopRecordingAndAwaitFiles(count: 1, timeout: timeout);
    return files.first;
  }

  /// Stops recording and completes with the first [count] finished files,
  /// in arrival order.
  ///
  /// Pass `count: 2` for a dual-camera recording that is not composited,
  /// which finalizes one file per camera:
  ///
  /// ```dart
  /// final files = await media.stopRecordingAndAwaitFiles(count: 2);
  /// final back = files.firstWhere((f) => f.cameraId == backCameraId);
  /// ```
  ///
  /// Throws [TimeoutException] when fewer than [count] files arrive within
  /// [timeout], and rethrows whatever [stopRecording] throws.
  Future<List<VideoFileReady>> stopRecordingAndAwaitFiles({
    required int count,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final files = <VideoFileReady>[];
    final arrived = Completer<void>();
    final subscription = videoFileStream.listen((file) {
      files.add(file);
      if (files.length >= count && !arrived.isCompleted) arrived.complete();
    });
    try {
      await stopRecording();
      await arrived.future.timeout(timeout);
      return files.sublist(0, count);
    } finally {
      await subscription.cancel();
    }
  }

  /// Records for [duration], then stops and returns the finished file.
  ///
  /// Convenience for fixed-length clips; see [startRecording] for the
  /// parameters.
  Future<VideoFileReady> recordFor(
    Duration duration, {
    String? outputDirectory,
    int? videoBitrate,
    bool audioEnabled = true,
    DuetVideoCodec codec = DuetVideoCodec.h264,
    Duration fileTimeout = const Duration(seconds: 10),
  }) async {
    await startRecording(
      outputDirectory: outputDirectory,
      videoBitrate: videoBitrate,
      audioEnabled: audioEnabled,
      codec: codec,
    );
    await Future<void>.delayed(duration);
    return await stopRecordingAndAwaitFile(timeout: fileTimeout);
  }

  /// Pauses the current recording.
  Future<void> pauseRecording() => _platform.pauseRecording();

  /// Resumes a paused recording.
  Future<void> resumeRecording() => _platform.resumeRecording();

  /// Stops recording. Listen on [captureEventStream] for
  /// [VideoFileReady] events with the output file path(s).
  Future<void> stopRecording() => _platform.stopRecording();

  /// Stops the camera preview.
  Future<void> stopPreview() => _platform.stopPreview();

  /// Releases all resources. Call [initialize] to reuse.
  Future<void> dispose() => _platform.dispose();

  /// Takes a single photo on demand.
  ///
  /// Returns the absolute file path of the captured photo.
  /// In dual mode, [cameraId] selects which camera to use.
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) => _platform.takePicture(
    cameraId: cameraId,
    jpegQuality: jpegQuality,
    flash: flash,
  );

  /// Starts automatic photo capture with the given [config].
  ///
  /// Photos are emitted as [PhotoCaptured] events.
  Future<void> startAutoCapture(DuetPhotoCaptureConfig config) =>
      _platform.startAutoCapture(config);

  /// Stops automatic photo capture.
  Future<void> stopAutoCapture() => _platform.stopAutoCapture();

  /// Starts native-side frame analysis for motion/human detection.
  ///
  /// Detection runs entirely in native code on the camera thread.
  /// Results are emitted on [analysisStream] — no pixel data crosses
  /// the platform channel.
  ///
  /// When [DuetFrameAnalysisConfig.modelPath] points to a TFLite
  /// object-detection model, native runs it on analyzed frames;
  /// detections appear on [analysisStream] and auto-trigger whatever
  /// [DuetFrameAnalysisConfig.actions] enables — any combination of
  /// photo, recording, and streaming, each targeting the camera that
  /// detected. See [DuetFrameAnalysisConfig] for every knob and its
  /// default; the no-argument call runs motion-only analysis on the
  /// back camera.
  ///
  /// Detection-triggered streaming stops
  /// [DuetStreamConfig.duration] after the last detection (each new
  /// detection extends the window; null uses the native 10-second
  /// default). Detection-triggered recording stops
  /// [DuetDetectionActions.recordingDuration] after the last detection
  /// (null records until stopped manually).
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]) => _platform.startFrameAnalysis(config);

  /// Stops native-side frame analysis.
  Future<void> stopFrameAnalysis() => _platform.stopFrameAnalysis();

  /// Copies a finished capture (photo or video) into the device gallery
  /// and returns the gallery identifier (Android content URI / iOS
  /// PHAsset localIdentifier). The source file is left in place.
  ///
  /// Android inserts via scoped MediaStore into `Pictures/<album>` or
  /// `Movies/<album>` (no permission needed on API 29+). iOS adds to the
  /// photo library — declare `NSPhotoLibraryAddUsageDescription`.
  /// [latitude]/[longitude] write GPS EXIF into photos (Android) and
  /// attach a PhotoKit location to photos and videos (iOS); pass them
  /// from your own location source — the plugin never touches location
  /// permissions. Not supported on macOS.
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  }) => _platform.saveToGallery(
    filePath,
    album: album,
    latitude: latitude,
    longitude: longitude,
  );

  /// Hot-swaps the object-detection model on every active analyzer
  /// without restarting analysis (or the preview, or motion detection).
  ///
  /// The load runs on the analyzer's worker thread: analysis keeps
  /// running on the old model until the swap lands, and the returned
  /// future resolves once the new model is live. On a failed load the
  /// previous model keeps running (the native swap is atomic) and the
  /// future completes with a `model_load_failed` error; with no active
  /// analysis it completes with `no_analysis`. In dual mode the swap
  /// applies to both analyzers. The consecutive-hit filter resets —
  /// class ids change meaning with the model — but tracker state in
  /// overlays is unaffected (track ids persist through the swap).
  ///
  /// Not supported on macOS (no object detection there).
  Future<void> setDetectionModel(String modelPath) =>
      _platform.setDetectionModel(modelPath);

  /// Stream of motion/human detection results from native analysis.
  Stream<DuetAnalysisResult> get analysisStream => _platform.analysisStream;

  /// Suspends or resumes frame analysis without unloading the model, so
  /// resuming is immediate. Set `suspendWhenIdle` on the analysis config
  /// to have this driven automatically by whether anything is listening.
  Future<void> setAnalysisSuspended({required bool suspended}) =>
      _platform.setAnalysisSuspended(suspended: suspended);

  /// Starts streaming JPEG frames to [streamFrameStream], independent of
  /// detection.
  ///
  /// With the default config ([DuetStreamConfig.duration] null) the
  /// stream runs until [stopStreaming]; set a duration to auto-stop
  /// after that long. (Detection-triggered streams configured via
  /// [startFrameAnalysis] treat a null duration as the native 10-second
  /// post-detection window instead.)
  ///
  /// [DuetStreamConfig.live] sets the size, aspect ratio and quality of
  /// the frames; read `DuetStreamFrame.width` and `height` for what was
  /// delivered. Calling this again while streaming replaces the config,
  /// which is how a running stream changes size:
  ///
  /// ```dart
  /// await media.startStreaming(
  ///   const DuetStreamConfig(
  ///     fps: 10,
  ///     live: DuetLiveFrameSettings(
  ///       size: DuetLiveFrameSize.bounds(width: 1280, height: 720),
  ///       aspectRatio: DuetLiveAspectRatio.sixteenByNine,
  ///     ),
  ///   ),
  /// );
  /// ```
  Future<void> startStreaming([
    DuetStreamConfig config = const DuetStreamConfig(),
  ]) => _platform.startStreaming(config);

  /// Stops frame streaming (manual or detection-triggered).
  Future<void> stopStreaming() => _platform.stopStreaming();

  /// Turns the torch on or off.
  ///
  /// [cameraId] selects the camera in dual mode (null = the camera that
  /// has a torch, typically back). Emits a [CaptureError] event if the
  /// camera has no flash unit.
  Future<void> setTorch(bool enabled, {String? cameraId}) =>
      _platform.setTorch(enabled, cameraId: cameraId);

  /// Sets the zoom level (1.0 = no zoom), clamped to the camera's
  /// supported range. [cameraId] selects the camera in dual mode
  /// (null = primary).
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp}) =>
      _platform.setZoom(zoom, cameraId: cameraId, ramp: ramp);

  /// Sets the auto-focus/metering point in normalized preview
  /// coordinates (0.0–1.0, x right, y down, relative to the upright
  /// preview) — e.g. from a tap on the preview.
  ///
  /// A null [point] resets to continuous auto-focus. [cameraId] selects
  /// the camera in dual mode (null = primary).
  Future<void> setFocusPoint(Offset? point, {String? cameraId}) =>
      _platform.setFocusPoint(point, cameraId: cameraId);

  /// Sets the auto-exposure metering point (same coordinate contract as
  /// [setFocusPoint]). A null [point] resets to default metering.
  Future<void> setExposurePoint(Offset? point, {String? cameraId}) =>
      _platform.setExposurePoint(point, cameraId: cameraId);

  /// Sets the exposure-compensation offset in EV stops (0.0 resets).
  ///
  /// The value is clamped — and on Android quantized to
  /// [DuetCameraDescription.exposureOffsetStep] — to the camera's
  /// supported range ([DuetCameraDescription.minExposureOffset] /
  /// [DuetCameraDescription.maxExposureOffset]). [cameraId] selects the
  /// camera in dual mode (null = primary).
  Future<void> setExposureOffset(double offset, {String? cameraId}) =>
      _platform.setExposureOffset(offset, cameraId: cameraId);

  /// Locks ([DuetFocusMode.locked]) or releases ([DuetFocusMode.auto])
  /// the focus at its current lens position — e.g. after focusing on a
  /// subject via [setFocusPoint], lock to keep it sharp through scene
  /// changes. `DuetCameraPreview` wires this to long-press by default.
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId}) =>
      _platform.setFocusMode(mode, cameraId: cameraId);

  /// Locks ([DuetExposureMode.locked]) or releases
  /// ([DuetExposureMode.auto]) the auto-exposure at its current values.
  Future<void> setExposureMode(DuetExposureMode mode, {String? cameraId}) =>
      _platform.setExposureMode(mode, cameraId: cameraId);

  /// Stream of JPEG camera frames emitted while streaming is active —
  /// ready for `Image.memory` display or upload to a backend.
  Stream<DuetStreamFrame> get streamFrameStream => _platform.streamFrameStream;

  /// Stream of display-rotation changes in degrees (0/90/180/270), emitted
  /// on device rotation and once at startup. Combine with each camera's
  /// sensor orientation to keep previews upright:
  /// back camera: `(sensorOrientation - rotation + 360) % 360`,
  /// front camera: `(sensorOrientation + rotation) % 360` (then mirrored).
  Stream<int> get deviceRotationStream => _platform.deviceRotationStream;

  /// The most recent display rotation in degrees (0/90/180/270), or null
  /// when the platform has not reported one yet. Use this to seed rotation
  /// state when subscribing to [deviceRotationStream] after
  /// initialization.
  int? get deviceRotation => _platform.deviceRotation;
}
