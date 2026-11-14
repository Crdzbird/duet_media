import 'dart:async';

import 'package:duet_media/src/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Offset;

/// Immutable snapshot of everything a camera UI renders, published by
/// [DuetCameraController].
///
/// The lifecycle fields ([state] and the `is*` getters derived from it)
/// mirror the NATIVE session state — the controller never hand-tracks
/// recording flags, so a thermal auto-stop or a detection-triggered
/// recording is reflected here exactly like a manual one. Control fields
/// ([zoom], [torchEnabled], …) track the last value the controller sent.
@immutable
class DuetCameraValue {
  /// Creates a value snapshot; see [DuetCameraValue.uninitialized] for
  /// the starting state.
  const DuetCameraValue({
    this.isInitialized = false,
    this.textureIds,
    this.capabilities,
    this.activeCameraId,
    this.state = const DuetUninitialized(),
    this.isAnalyzing = false,
    this.isStreaming = false,
    this.zoom = 1.0,
    this.torchEnabled = false,
    this.exposureOffset = 0.0,
    this.focusLocked = false,
    this.exposureLocked = false,
    this.deviceRotationDegrees = 0,
    this.lastError,
    this.lastInfo,
    this.lastPhotoPath,
    this.lastVideoPath,
  });

  /// The state before [DuetCameraController.initialize] completes.
  const DuetCameraValue.uninitialized() : this();

  /// Whether [DuetCameraController.initialize] has completed.
  final bool isInitialized;

  /// Texture ids for `DuetCameraPreview` / `Texture` widgets (null until
  /// initialized).
  final DuetTextureIds? textureIds;

  /// Device capabilities queried during initialize.
  final DuetDeviceCapabilities? capabilities;

  /// The camera a single-mode session currently runs (kept current by
  /// [DuetCameraController.switchCamera]); the back camera id in dual
  /// mode.
  final String? activeCameraId;

  /// The native session lifecycle state (source of truth — updated from
  /// the platform's state stream, not by controller bookkeeping).
  final DuetRecordingState state;

  /// Whether a recording is active (running or paused).
  bool get isRecording => state is DuetRecording || state is DuetPaused;

  /// Whether an active recording is paused.
  bool get isPaused => state is DuetPaused;

  /// Whether the preview is running (recording implies previewing).
  bool get isPreviewing =>
      state is DuetPreviewing || state is DuetRecording || state is DuetPaused;

  /// Whether native frame analysis is running (command-tracked: the
  /// native side has no lifecycle state for analysis).
  final bool isAnalyzing;

  /// Whether manual frame streaming is running (command-tracked).
  final bool isStreaming;

  /// The last zoom level sent (the target while a ramp is in flight).
  final double zoom;

  /// The last torch state sent.
  final bool torchEnabled;

  /// The last exposure-compensation offset sent, in EV stops.
  final double exposureOffset;

  /// Whether focus is locked ([DuetCameraController.setFocusMode]).
  final bool focusLocked;

  /// Whether auto-exposure is locked
  /// ([DuetCameraController.setExposureMode]).
  final bool exposureLocked;

  /// Current display rotation in degrees (0/90/180/270), from the
  /// platform rotation stream.
  final int deviceRotationDegrees;

  /// The most recent capture error, sticky until the next error or
  /// [DuetCameraController.clearError]. Errors that change the lifecycle
  /// also surface through [state] as [DuetError].
  final CaptureError? lastError;

  /// The most recent informational notice (e.g. thermal degradation).
  final CaptureInfo? lastInfo;

  /// Path of the most recent photo (manual, auto or detection-triggered).
  final String? lastPhotoPath;

  /// Path of the most recent finalized recording.
  final String? lastVideoPath;

  static const Object _unset = Object();

  /// Copies with the given fields replaced.
  DuetCameraValue copyWith({
    bool? isInitialized,
    Object? textureIds = _unset,
    Object? capabilities = _unset,
    Object? activeCameraId = _unset,
    DuetRecordingState? state,
    bool? isAnalyzing,
    bool? isStreaming,
    double? zoom,
    bool? torchEnabled,
    double? exposureOffset,
    bool? focusLocked,
    bool? exposureLocked,
    int? deviceRotationDegrees,
    Object? lastError = _unset,
    Object? lastInfo = _unset,
    Object? lastPhotoPath = _unset,
    Object? lastVideoPath = _unset,
  }) => DuetCameraValue(
    isInitialized: isInitialized ?? this.isInitialized,
    textureIds: textureIds == _unset
        ? this.textureIds
        : textureIds as DuetTextureIds?,
    capabilities: capabilities == _unset
        ? this.capabilities
        : capabilities as DuetDeviceCapabilities?,
    activeCameraId: activeCameraId == _unset
        ? this.activeCameraId
        : activeCameraId as String?,
    state: state ?? this.state,
    isAnalyzing: isAnalyzing ?? this.isAnalyzing,
    isStreaming: isStreaming ?? this.isStreaming,
    zoom: zoom ?? this.zoom,
    torchEnabled: torchEnabled ?? this.torchEnabled,
    exposureOffset: exposureOffset ?? this.exposureOffset,
    focusLocked: focusLocked ?? this.focusLocked,
    exposureLocked: exposureLocked ?? this.exposureLocked,
    deviceRotationDegrees: deviceRotationDegrees ?? this.deviceRotationDegrees,
    lastError: lastError == _unset
        ? this.lastError
        : lastError as CaptureError?,
    lastInfo: lastInfo == _unset ? this.lastInfo : lastInfo as CaptureInfo?,
    lastPhotoPath: lastPhotoPath == _unset
        ? this.lastPhotoPath
        : lastPhotoPath as String?,
    lastVideoPath: lastVideoPath == _unset
        ? this.lastVideoPath
        : lastVideoPath as String?,
  );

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
    final caps = capabilities;
    if (id == null || caps == null) return null;
    for (final camera in caps.cameras) {
      if (camera.id == id) return camera;
    }
    return null;
  }
}

/// A [ValueNotifier]-based controller for duet_media, mirroring the
/// official camera plugin's ergonomics: one listenable [value] carries
/// everything a camera UI renders, so widgets rebuild off a single
/// `ValueListenableBuilder` instead of hand-wiring five streams and
/// tracking recording flags themselves.
///
/// ```dart
/// final controller = DuetCameraController();
/// await controller.initialize(
///   mode: SingleCameraMode(cameraId: back.id),
/// );
/// await controller.startPreview();
/// // ...
/// ValueListenableBuilder<DuetCameraValue>(
///   valueListenable: controller,
///   builder: (context, value, _) => value.isRecording
///       ? StopButton(onPressed: controller.stopRecording)
///       : RecordButton(onPressed: controller.startRecording),
/// );
/// ```
///
/// Lifecycle flags come from the NATIVE state stream, so auto-stops
/// (max duration, thermal, detection windows) are reflected without any
/// app-side bookkeeping — the class of bugs the hand-rolled example
/// state suffered from. The raw [DuetMedia] streams stay available via
/// [media] for power users; using both at once is fine.
class DuetCameraController extends ValueNotifier<DuetCameraValue> {
  /// Creates a controller. Optionally wraps an existing [media] facade
  /// (a fresh one is created otherwise).
  DuetCameraController({DuetMedia? media})
    : media = media ?? DuetMedia(),
      super(const DuetCameraValue.uninitialized());

  /// The wrapped facade — the raw streams
  /// ([DuetMedia.analysisStream], [DuetMedia.streamFrameStream], …)
  /// remain fully usable alongside the controller.
  final DuetMedia media;

  final List<StreamSubscription<void>> _subscriptions = [];
  bool _disposed = false;

  final Stopwatch _recordingClock = Stopwatch();
  bool _backgroundRecording = false;

  /// How long the current recording has been running, not counting time
  /// spent paused. Zero when nothing is recording.
  ///
  /// Driven by the native state, so a recording that was started by a
  /// detection or stopped by a duration limit is timed like a manual one.
  /// Read it from a ticker to draw a recording timer:
  ///
  /// ```dart
  /// Stream.periodic(const Duration(seconds: 1))
  ///     .map((_) => controller.recordingElapsed);
  /// ```
  Duration get recordingElapsed => _recordingClock.elapsed;

  /// Whether the active recording was started with a `background`
  /// configuration, and so is meant to survive the app being hidden.
  bool get keepsRecordingInBackground => _backgroundRecording;

  void _onState(DuetRecordingState state) {
    _update((v) => v.copyWith(state: state));
    if (state is DuetRecording) {
      _recordingClock.start();
      return;
    }
    _recordingClock.stop();
    if (state is DuetPaused) return;
    _recordingClock.reset();
    _backgroundRecording = false;
  }

  // Last successful initialize() arguments, replayed by [reinitialize]
  // (the recovery path).
  DuetCameraMode? _lastMode;
  DuetResolutionConfig? _lastPrimaryResolution;
  DuetResolutionConfig? _lastSecondaryResolution;
  bool _lastPreviewEnabled = true;

  /// Initializes a single-camera session on the first camera facing
  /// [lens], and starts the preview.
  ///
  /// The shortest path from nothing to a live camera — it resolves the
  /// camera id for you, so a caller does not have to query capabilities
  /// and search the list first:
  ///
  /// ```dart
  /// final controller = DuetCameraController();
  /// await controller.start();            // back camera, previewing
  /// ```
  ///
  /// Pass [cameraId] to open a specific camera instead, which is the only
  /// way to reach a device's *second* camera on a given side —
  /// `capabilities.camerasFacing(...)` lists them, and [lens] can only
  /// ever select the first:
  ///
  /// ```dart
  /// final caps = await DuetMedia().queryDeviceCapabilities();
  /// final fronts = caps.camerasFacing(DuetLensDirection.front);
  /// await controller.start(cameraId: fronts.last.id);   // the other one
  /// ```
  ///
  /// Throws [StateError] when the device has no camera facing [lens], or
  /// when [cameraId] is not a camera this device reports. Check
  /// `capabilities.hasFrontCamera` first if a missing front camera is
  /// possible.
  Future<void> start({
    DuetLensDirection lens = DuetLensDirection.back,
    String? cameraId,
    DuetResolutionConfig? resolution,
    bool previewEnabled = true,
  }) async {
    final capabilities = await media.queryDeviceCapabilities();
    // An explicit id wins over [lens] — the caller has already chosen,
    // and silently re-resolving by lens could open a different camera
    // than the one they picked out of the list.
    final camera = cameraId != null
        ? capabilities.cameraById(cameraId)
        : capabilities.cameraFacing(lens);
    if (camera == null) {
      throw StateError(
        cameraId != null
            ? 'This device reports no camera with id "$cameraId" '
                  '(available: '
                  '${capabilities.cameras.map((c) => c.id).join(", ")})'
            : 'This device has no ${lens.name}-facing camera',
      );
    }
    await initialize(
      mode: SingleCameraMode(cameraId: camera.id),
      primaryResolution: resolution,
      previewEnabled: previewEnabled,
    );
    await startPreview();
  }

  /// Initializes a dual-camera session (front + back) and starts the
  /// preview.
  ///
  /// Throws [StateError] when the device cannot run both cameras at
  /// once — check `capabilities.supportsDualCamera` first, since this is
  /// hardware-dependent and common devices lack it.
  Future<void> startDual({
    DuetResolutionConfig? resolution,
    DuetResolutionConfig? secondaryResolution,
  }) async {
    final capabilities = await media.queryDeviceCapabilities();
    final back = capabilities.backCamera;
    final front = capabilities.frontCamera;
    if (!capabilities.supportsDualCamera || back == null || front == null) {
      throw StateError('This device does not support dual-camera capture');
    }
    await initialize(
      mode: DualCameraMode(frontCameraId: front.id, backCameraId: back.id),
      primaryResolution: resolution,
      secondaryResolution: secondaryResolution,
    );
    await startPreview();
  }

  /// Queries capabilities, initializes the session, and starts mirroring
  /// the platform streams into [value].
  ///
  /// [mode] follows [DuetMedia.initialize]. On failure the error is
  /// rethrown after being recorded in [DuetCameraValue.lastError].
  Future<void> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
  }) async {
    _listen();
    try {
      final capabilities = await media.queryDeviceCapabilities();
      final ids = await media.initialize(
        mode: mode,
        primaryResolution: primaryResolution,
        secondaryResolution: secondaryResolution,
        previewEnabled: previewEnabled,
      );
      final activeId = switch (mode) {
        SingleCameraMode(:final cameraId) => cameraId,
        DualCameraMode(:final backCameraId) => backCameraId,
      };
      _lastMode = mode;
      _lastPrimaryResolution = primaryResolution;
      _lastSecondaryResolution = secondaryResolution;
      _lastPreviewEnabled = previewEnabled;
      _update(
        (v) => v.copyWith(
          isInitialized: true,
          textureIds: ids,
          capabilities: capabilities,
          activeCameraId: activeId,
          state: media.state,
        ),
      );
    } on Exception catch (e) {
      _update(
        (v) => v.copyWith(
          lastError: CaptureError(message: e.toString()),
        ),
      );
      rethrow;
    }
  }

  /// Tears the native session down and re-runs the last successful
  /// [initialize] — the hard-recovery step after a fatal camera loss
  /// (see `DuetCameraRecovery`). The controller stays usable throughout;
  /// [value] passes through an uninitialized snapshot while the session
  /// rebuilds. Throws [StateError] when [initialize] never succeeded.
  Future<void> reinitialize() async {
    final mode = _lastMode;
    if (mode == null) {
      throw StateError('reinitialize() before a successful initialize()');
    }
    await media.dispose();
    _update(
      (v) => v.copyWith(
        isInitialized: false,
        textureIds: null,
        state: const DuetUninitialized(),
        isAnalyzing: false,
        isStreaming: false,
        zoom: 1,
        torchEnabled: false,
        exposureOffset: 0,
        focusLocked: false,
        exposureLocked: false,
      ),
    );
    await initialize(
      mode: mode,
      primaryResolution: _lastPrimaryResolution,
      secondaryResolution: _lastSecondaryResolution,
      previewEnabled: _lastPreviewEnabled,
    );
  }

  void _listen() {
    if (_subscriptions.isNotEmpty) return;
    // Seed from the platform's cached rotation: the one-shot startup
    // event may have fired before this controller subscribed.
    final cachedRotation = media.deviceRotation;
    if (cachedRotation != null) {
      _update((v) => v.copyWith(deviceRotationDegrees: cachedRotation));
    }
    _subscriptions
      ..add(media.stateStream.listen(_onState))
      ..add(media.captureEventStream.listen(_onCaptureEvent))
      ..add(
        media.deviceRotationStream.listen(
          (degrees) =>
              _update((v) => v.copyWith(deviceRotationDegrees: degrees)),
        ),
      );
  }

  void _onCaptureEvent(DuetCaptureEvent event) {
    switch (event) {
      case CaptureError():
        _update((v) => v.copyWith(lastError: event));
      case CaptureInfo():
        _update((v) => v.copyWith(lastInfo: event));
      case PhotoCaptured(:final filePath):
        _update((v) => v.copyWith(lastPhotoPath: filePath));
      case VideoFileReady(:final filePath):
        _update((v) => v.copyWith(lastVideoPath: filePath));
      case StateChanged():
        break; // Mirrored via stateStream.
    }
  }

  void _update(DuetCameraValue Function(DuetCameraValue) transform) {
    if (_disposed) return;
    value = transform(value);
  }

  /// Clears [DuetCameraValue.lastError].
  void clearError() => _update((v) => v.copyWith(lastError: null));

  // ---------------------------------------------------------------------
  // Lifecycle commands (state lands via the native state stream)
  // ---------------------------------------------------------------------

  /// Starts the camera preview.
  Future<void> startPreview() => media.startPreview();

  /// Stops the camera preview.
  Future<void> stopPreview() => media.stopPreview();

  /// Starts recording; see [DuetMedia.startRecording].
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
  }) async {
    await media.startRecording(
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
    _backgroundRecording = background != null;
  }

  /// Stops recording and completes with the finished file; see
  /// [DuetMedia.stopRecordingAndAwaitFile].
  Future<VideoFileReady> stopRecordingAndAwaitFile({
    Duration timeout = const Duration(seconds: 10),
  }) => media.stopRecordingAndAwaitFile(timeout: timeout);

  /// Stops recording and completes with the first [count] finished files;
  /// see [DuetMedia.stopRecordingAndAwaitFiles]. Pass `count: 2` for a
  /// dual-camera recording that is not composited.
  Future<List<VideoFileReady>> stopRecordingAndAwaitFiles({
    required int count,
    Duration timeout = const Duration(seconds: 10),
  }) => media.stopRecordingAndAwaitFiles(count: count, timeout: timeout);

  /// Pauses the active recording.
  Future<void> pauseRecording() => media.pauseRecording();

  /// Resumes a paused recording.
  Future<void> resumeRecording() => media.resumeRecording();

  /// Stops the active recording ([DuetCameraValue.lastVideoPath] carries
  /// the finalized file once `videoFileReady` arrives).
  Future<void> stopRecording() => media.stopRecording();

  /// Captures a still photo; also recorded in
  /// [DuetCameraValue.lastPhotoPath].
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) async {
    final path = await media.takePicture(
      cameraId: cameraId,
      jpegQuality: jpegQuality,
      flash: flash,
    );
    _update((v) => v.copyWith(lastPhotoPath: path));
    return path;
  }

  /// Switches the active camera in place; see [DuetMedia.switchCamera].
  ///
  /// Calls are serialized: a switch requested while another is in flight
  /// starts only after the first one settles, so a double tap on a flip
  /// button cannot overlap two native switches. Zoom, exposure offset and
  /// the focus and exposure locks are per-camera, so their tracked values
  /// return to the defaults the new camera starts with.
  Future<void> switchCamera(String cameraId) {
    final next = _switchQueue.then((_) => _switchCameraNow(cameraId));
    _switchQueue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _switchQueue = Future<void>.value();

  /// Switches to the first camera facing the other way: back to front, or
  /// front to back.
  ///
  /// Throws [StateError] before [initialize], and when the device has no
  /// camera facing the other way.
  Future<void> flipCamera() {
    final current = value.activeCamera;
    final capabilities = value.capabilities;
    if (current == null || capabilities == null) {
      throw StateError('flipCamera() before a successful initialize()');
    }
    final other = current.lensDirection == DuetLensDirection.front
        ? DuetLensDirection.back
        : DuetLensDirection.front;
    final target = capabilities.cameraFacing(other);
    if (target == null) {
      throw StateError('This device has no ${other.name}-facing camera');
    }
    return switchCamera(target.id);
  }

  Future<void> _switchCameraNow(String cameraId) async {
    await media.switchCamera(cameraId);
    _update(
      (v) => v.copyWith(
        activeCameraId: cameraId,
        isAnalyzing: false,
        isStreaming: false,
        zoom: 1,
        exposureOffset: 0,
        focusLocked: false,
        exposureLocked: false,
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Analysis & streaming (command-tracked flags)
  // ---------------------------------------------------------------------

  /// Starts native frame analysis; see [DuetMedia.startFrameAnalysis].
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]) async {
    await media.startFrameAnalysis(config);
    _update((v) => v.copyWith(isAnalyzing: true));
  }

  /// Stops native frame analysis.
  Future<void> stopFrameAnalysis() async {
    await media.stopFrameAnalysis();
    _update((v) => v.copyWith(isAnalyzing: false));
  }

  /// Saves a finished capture to the device gallery; see
  /// [DuetMedia.saveToGallery].
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  }) => media.saveToGallery(
    filePath,
    album: album,
    latitude: latitude,
    longitude: longitude,
  );

  /// Hot-swaps the detection model; see [DuetMedia.setDetectionModel].
  Future<void> setDetectionModel(String modelPath) =>
      media.setDetectionModel(modelPath);

  /// Starts manual JPEG frame streaming.
  Future<void> startStreaming([
    DuetStreamConfig config = const DuetStreamConfig(),
  ]) async {
    await media.startStreaming(config);
    _update((v) => v.copyWith(isStreaming: true));
  }

  /// Stops frame streaming.
  Future<void> stopStreaming() async {
    await media.stopStreaming();
    _update((v) => v.copyWith(isStreaming: false));
  }

  // ---------------------------------------------------------------------
  // Controls (tracked in [value])
  // ---------------------------------------------------------------------

  /// Sets zoom (optionally ramped); tracked in [DuetCameraValue.zoom].
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp}) async {
    await media.setZoom(zoom, cameraId: cameraId, ramp: ramp);
    _update((v) => v.copyWith(zoom: zoom));
  }

  /// Toggles the torch; tracked in [DuetCameraValue.torchEnabled].
  Future<void> setTorch({required bool enabled, String? cameraId}) async {
    await media.setTorch(enabled, cameraId: cameraId);
    _update((v) => v.copyWith(torchEnabled: enabled));
  }

  /// Sets the exposure-compensation offset in EV stops; tracked in
  /// [DuetCameraValue.exposureOffset].
  Future<void> setExposureOffset(double offset, {String? cameraId}) async {
    await media.setExposureOffset(offset, cameraId: cameraId);
    _update((v) => v.copyWith(exposureOffset: offset));
  }

  /// Sets the focus metering point (null resets).
  Future<void> setFocusPoint(Offset? point, {String? cameraId}) =>
      media.setFocusPoint(point, cameraId: cameraId);

  /// Sets the exposure metering point (null resets).
  Future<void> setExposurePoint(Offset? point, {String? cameraId}) =>
      media.setExposurePoint(point, cameraId: cameraId);

  /// Locks/releases focus; tracked in [DuetCameraValue.focusLocked].
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId}) async {
    await media.setFocusMode(mode, cameraId: cameraId);
    _update((v) => v.copyWith(focusLocked: mode == DuetFocusMode.locked));
  }

  /// Locks/releases exposure; tracked in
  /// [DuetCameraValue.exposureLocked].
  Future<void> setExposureMode(
    DuetExposureMode mode, {
    String? cameraId,
  }) async {
    await media.setExposureMode(mode, cameraId: cameraId);
    _update(
      (v) => v.copyWith(exposureLocked: mode == DuetExposureMode.locked),
    );
  }

  /// Tears the session down and resets [value]. The controller cannot be
  /// reused afterwards (create a new one), matching [ValueNotifier]'s
  /// dispose contract.
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    try {
      await media.dispose();
    } finally {
      super.dispose();
    }
  }
}
