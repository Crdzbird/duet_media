import 'dart:async';

import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

/// Maps between public model types and Pigeon-generated API types.
extension on DuetCameraMode {
  ApiCameraMode toApi() => switch (this) {
    SingleCameraMode(:final cameraId) => ApiCameraMode(
      type: ApiCameraModeType.single,
      cameraId: cameraId,
    ),
    DualCameraMode(:final frontCameraId, :final backCameraId) => ApiCameraMode(
      type: ApiCameraModeType.dual,
      frontCameraId: frontCameraId,
      backCameraId: backCameraId,
    ),
  };
}

extension on DuetResolutionConfig {
  ApiResolutionConfig toApi() => ApiResolutionConfig(
    preset: ApiResolutionPreset.values.byName(preset.name),
    fps: fps,
    stabilization: stabilization.name,
  );
}

extension on DuetPhotoCaptureConfig {
  ApiAutoCaptureConfig toApi() => switch (this) {
    TimedPhotoCapture(:final interval) => ApiAutoCaptureConfig(
      type: ApiAutoCaptureType.timed,
      intervalMs: interval.inMilliseconds,
    ),
    FrameIntervalPhotoCapture(:final frameCount) => ApiAutoCaptureConfig(
      type: ApiAutoCaptureType.frameInterval,
      frameCount: frameCount,
    ),
  };
}

extension on ApiDeviceCapabilities {
  DuetDeviceCapabilities toModel() => DuetDeviceCapabilities(
    supportsDualCamera: supportsDualCamera,
    maxSingleResolution: DuetResolutionPreset.values.byName(
      maxSingleResolution.name,
    ),
    maxDualResolution: maxDualResolution != null
        ? DuetResolutionPreset.values.byName(maxDualResolution!.name)
        : null,
    cameras: cameras.map((c) => c.toModel()).toList(),
    // Nullable on the wire for compatibility with hosts that predate the
    // field; absent means the host cannot report it, which is the same
    // user-visible state as "no".
    supportsObjectDetection: supportsObjectDetection ?? false,
    // A host predating this field reports nothing; fall back to what the
    // old wire format could express — dual means 2, otherwise 1 — rather
    // than to a made-up number. Never below 1: a device with a camera can
    // always run one.
    maxConcurrentCameras: maxConcurrentCameras ?? (supportsDualCamera ? 2 : 1),
    concurrentCameraSets: [
      for (final set
          in concurrentCameraSets ?? const <ApiConcurrentCameraSet>[])
        set.cameraIds,
    ],
  );
}

extension on ApiCameraDescription {
  DuetCameraDescription toModel() => DuetCameraDescription(
    id: id,
    lensDirection: DuetLensDirection.values.byName(lensDirection.name),
    sensorOrientation: sensorOrientation,
    minZoom: minZoom,
    maxZoom: maxZoom,
    minExposureOffset: minExposureOffset,
    maxExposureOffset: maxExposureOffset,
    exposureOffsetStep: exposureOffsetStep,
    hasFlash: hasFlash,
    maxFps: maxFps,
    maxHighSpeedFps: maxHighSpeedFps,
    physicalCameraIds: physicalCameraIds ?? const [],
  );
}

extension on ApiTextureIds {
  DuetTextureIds toModel() => DuetTextureIds(
    primary: primary,
    secondary: secondary,
    primaryOrientation: primaryOrientation ?? 0,
    secondaryOrientation: secondaryOrientation ?? 0,
    primaryWidth: primaryWidth ?? 1920,
    primaryHeight: primaryHeight ?? 1080,
    secondaryWidth: secondaryWidth ?? 1920,
    secondaryHeight: secondaryHeight ?? 1080,
  );
}

extension on ApiCaptureEvent {
  /// Maps a native event to its model, or null when the event type is
  /// unknown (logged and dropped — a newer native may emit event types an
  /// older Dart layer has no use for, and surfacing them as errors would
  /// be noise). Events of a known type that arrive without their required
  /// fields map to a [CaptureError] with [DuetErrorCode.malformedEvent]
  /// instead of throwing inside the platform-channel handler.
  DuetCaptureEvent? toModel() {
    CaptureError malformed() => CaptureError(
      message:
          'Malformed $type event from native '
          '(filePath: $filePath, cameraId: $cameraId, '
          'stateName: $stateName)',
      code: DuetErrorCode.malformedEvent,
      cameraId: cameraId,
    );
    switch (type) {
      case 'videoFileReady':
        final filePath = this.filePath;
        final cameraId = this.cameraId;
        if (filePath == null || cameraId == null) return malformed();
        return VideoFileReady(
          filePath: filePath,
          cameraId: cameraId,
          thumbnailPath: thumbnailPath,
          hasAudio: hasAudio ?? false,
        );
      case 'photoCaptured':
        final filePath = this.filePath;
        final cameraId = this.cameraId;
        if (filePath == null || cameraId == null) return malformed();
        return PhotoCaptured(filePath: filePath, cameraId: cameraId);
      case 'stateChanged':
        final stateName = this.stateName;
        if (stateName == null) return malformed();
        return StateChanged(stateName: stateName);
      case 'info':
        final message = this.message;
        if (message == null) return malformed();
        return CaptureInfo(message: message, cameraId: cameraId);
      case 'cameraAvailable':
        final cameraId = this.cameraId;
        if (cameraId == null) return malformed();
        return CameraAvailable(
          message: message ?? 'Camera $cameraId is available again',
          cameraId: cameraId,
        );
      case 'error':
        final reason = this.reason;
        if (reason != null) {
          return CameraUnavailable(
            message: message ?? 'Camera unavailable',
            reason: DuetCameraLossReason.fromWire(reason),
            code: code,
            cameraId: cameraId,
          );
        }
        return CaptureError(
          message: message ?? 'Unknown error',
          code: code,
          cameraId: cameraId,
        );
      default:
        debugPrint('duet_media: dropping unknown capture event "$type"');
        return null;
    }
  }
}

/// An implementation of [DuetMediaPlatform] that uses Pigeon-generated
/// type-safe bindings.
class MethodChannelDuetMedia extends DuetMediaPlatform {
  /// Creates a [MethodChannelDuetMedia].
  ///
  /// The [messageChannelSuffix] must match the suffix used on the native
  /// side (e.g. `"android"` or `"ios"`) so that both [DuetMediaHostApi]
  /// (Dart → Native) and [DuetMediaFlutterApi] (Native → Dart) use the
  /// same channel names.
  MethodChannelDuetMedia({
    DuetMediaHostApi? hostApi,
    BinaryMessenger? binaryMessenger,
    String messageChannelSuffix = '',
  }) : _hostApi =
           hostApi ??
           DuetMediaHostApi(
             binaryMessenger: binaryMessenger,
             messageChannelSuffix: messageChannelSuffix,
           ),
       _messageChannelSuffix = messageChannelSuffix;

  final DuetMediaHostApi _hostApi;
  final String _messageChannelSuffix;

  /// Broadcast controllers are created lazily and live as long as this
  /// instance. They are deliberately NOT closed in [dispose]: a listener
  /// that subscribed before a dispose() and initialize() cycle (a
  /// controller, a recovery helper, a widget) keeps receiving events from
  /// the re-initialized session.
  StreamController<DuetCaptureEvent>? _eventController;
  StreamController<DuetAnalysisResult>? _analysisController;
  StreamController<DuetStreamFrame>? _streamFrameController;
  StreamController<int>? _rotationController;
  StreamController<DuetRecordingState>? _stateController;
  DuetRecordingState _state = const DuetUninitialized();
  int? _deviceRotation;
  bool _flutterApiSetUp = false;

  StreamController<DuetCaptureEvent> get _events =>
      _eventController ??= StreamController<DuetCaptureEvent>.broadcast();

  StreamController<DuetAnalysisResult> get _analysis =>
      _analysisController ??= StreamController<DuetAnalysisResult>.broadcast(
        onListen: _syncAnalysisSuspension,
        onCancel: _syncAnalysisSuspension,
      );

  StreamController<DuetStreamFrame> get _streamFrames =>
      _streamFrameController ??= StreamController<DuetStreamFrame>.broadcast();

  StreamController<int> get _rotation =>
      _rotationController ??= StreamController<int>.broadcast();

  StreamController<DuetRecordingState> get _states =>
      _stateController ??= StreamController<DuetRecordingState>.broadcast();

  /// Updates [_state] and notifies [stateStream] listeners — but only on
  /// an actual change, so command successes that confirm the current
  /// state stay silent.
  void _setState(DuetRecordingState next) {
    if (next == _state) return;
    _state = next;
    final controller = _stateController;
    if (controller != null && !controller.isClosed) {
      controller.add(next);
    }
  }

  void _ensureFlutterApiSetUp() {
    if (_flutterApiSetUp) return;
    _flutterApiSetUp = true;
    DuetMediaFlutterApi.setUp(
      _DuetMediaFlutterApiHandler(this),
      messageChannelSuffix: _messageChannelSuffix,
    );
  }

  /// Maps a native state name to a [DuetRecordingState]. Tolerates both the
  /// Android (`preview`/`idle`) and iOS (`previewing`/`initialized`)
  /// vocabularies. Returns null for names that do not map to a lifecycle
  /// state (e.g. `autoCapturing`), leaving the cached state unchanged.
  static DuetRecordingState? _stateFromName(String name) => switch (name) {
    'uninitialized' => const DuetUninitialized(),
    'idle' || 'initialized' => const DuetInitialized(),
    'preview' || 'previewing' => const DuetPreviewing(),
    'recording' => const DuetRecording(),
    'paused' => const DuetPaused(),
    _ => null,
  };

  /// Error codes that describe an informational notice or a failed
  /// side-operation while the session itself keeps running exactly as
  /// before. These must NOT clobber the lifecycle state: flipping a healthy
  /// `DuetRecording` to `DuetError` because the torch has no flash breaks
  /// every UI gating on the state. Unknown codes stay fatal — an
  /// unrecognized failure may well have killed the session, and the next
  /// native `StateChanged` corrects a false alarm.
  static const _nonLifecycleErrorCodes = <String?>{
    DuetErrorCode.recordingInfo,
    DuetErrorCode.dualConfigurationDowngraded,
    DuetErrorCode.malformedEvent,
    DuetErrorCode.modelLoadFailed,
    DuetErrorCode.streamCameraUnavailable,
    DuetErrorCode.autoCaptureError,
    DuetErrorCode.photoCaptureFailed,
    DuetErrorCode.unsupported,
    DuetErrorCode.operationError,
    DuetErrorCode.cameraInterrupted,
    DuetErrorCode.cameraRuntimeError,
  };

  /// Applies a native capture event to [_state] (native is the source of
  /// truth for the lifecycle) and forwards it to listeners.
  void _handleCaptureEvent(DuetCaptureEvent event) {
    switch (event) {
      case StateChanged(:final stateName):
        final mapped = _stateFromName(stateName);
        if (mapped != null) _setState(mapped);
      case CaptureError(:final message, :final code):
        // Informational / per-operation errors reach listeners via
        // [captureEventStream] below but leave the lifecycle state alone.
        if (!_nonLifecycleErrorCodes.contains(code)) {
          _setState(DuetError(message: message, code: code));
        }
      case VideoFileReady():
      case PhotoCaptured():
      case CaptureInfo():
        break;
    }
    final controller = _eventController;
    if (controller != null && !controller.isClosed) {
      controller.add(event);
    }
  }

  void _handleAnalysisResult(DuetAnalysisResult result) {
    final controller = _analysisController;
    if (controller != null && !controller.isClosed) {
      controller.add(result);
    }
  }

  void _handleStreamFrame(DuetStreamFrame frame) {
    final controller = _streamFrameController;
    if (controller != null && !controller.isClosed) {
      controller.add(frame);
    }
  }

  void _handleDeviceRotation(int degrees) {
    // Cached so late subscribers (a preview widget built after initialize)
    // can read the current rotation instead of missing the one-shot
    // startup event.
    _deviceRotation = degrees;
    final controller = _rotationController;
    if (controller != null && !controller.isClosed) {
      controller.add(degrees);
    }
  }

  /// Runs a host-API command, transitioning to [onSuccess] on success.
  ///
  /// A rejected command rethrows to the caller but does NOT touch the
  /// lifecycle state: the rejection means the session was left exactly as
  /// it was (double-start, pause on an unsupported API level, ...), and
  /// native emits a `CaptureError`/`StateChanged` event for any failure
  /// that really does change the session.
  Future<void> _runCommand(
    Future<void> Function() command, {
    DuetRecordingState? onSuccess,
  }) async {
    await command();
    if (onSuccess != null) _setState(onSuccess);
  }

  @override
  DuetRecordingState get state => _state;

  @override
  int? get deviceRotation => _deviceRotation;

  @override
  Stream<DuetRecordingState> get stateStream {
    _ensureFlutterApiSetUp();
    return _states.stream;
  }

  @override
  Stream<DuetCaptureEvent> get captureEventStream {
    _ensureFlutterApiSetUp();
    return _events.stream;
  }

  @override
  Future<DuetDeviceCapabilities> queryDeviceCapabilities() async {
    final result = await _hostApi.queryDeviceCapabilities();
    return result.toModel();
  }

  @override
  Future<DuetTextureIds> initialize({
    required DuetCameraMode mode,
    DuetResolutionConfig? primaryResolution,
    DuetResolutionConfig? secondaryResolution,
    bool previewEnabled = true,
  }) async {
    _ensureFlutterApiSetUp();
    try {
      final result = await _hostApi.initialize(
        mode.toApi(),
        primaryResolution?.toApi(),
        secondaryResolution?.toApi(),
        previewEnabled,
      );
      _setState(const DuetInitialized());
      return result.toModel();
    } on PlatformException catch (e) {
      _setState(
        DuetError(message: e.message ?? 'initialize failed', code: e.code),
      );
      rethrow;
    }
  }

  @override
  Future<void> startPreview() => _runCommand(
    _hostApi.startPreview,
    // Do NOT downgrade an active recording to "previewing". A background
    // recording (Android) keeps running while the app is away, so an app
    // that calls startPreview on resume — the natural thing to do — would
    // otherwise mark a live recording as stopped and lose its stop
    // button. The preview is already attached in that case; native
    // treats the call as a no-op.
    onSuccess: _state is DuetRecording || _state is DuetPaused
        ? null
        : const DuetPreviewing(),
  );

  @override
  Future<void> switchCamera(String cameraId) =>
      // No state transition: the session stays in whatever lifecycle state
      // it was in (previewing keeps previewing on the new camera).
      _hostApi.switchCamera(cameraId);

  @override
  Future<List<DuetCameraPerfStats>> getPerfStats() async {
    final stats = await _hostApi.getPerfStats();
    return stats
        .map(
          (s) => DuetCameraPerfStats(
            cameraId: s.cameraId,
            analyzedFrames: s.analyzedFrames,
            droppedFrames: s.droppedFrames,
            analyzedFps: s.analyzedFps,
            stagingCopyUs: s.stagingCopyUs,
            nativeAnalysisUs: s.nativeAnalysisUs,
            activeDelegate: s.activeDelegate,
            effectiveSkipFrames: s.effectiveSkipFrames,
          ),
        )
        .toList();
  }

  @override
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
  }) => _runCommand(
    () => _hostApi.startRecording(
      outputDirectory,
      videoBitrate,
      maxDuration?.inMilliseconds,
      audioEnabled,
      codec.name,
      engine.name,
      timelapseSpeed,
      composite == null
          ? null
          : ApiCompositeConfig(
              layout: composite.layout.name,
              pipPosition: composite.pipPosition.name,
              pipFraction: composite.pipFraction,
              frontIsMain: composite.frontIsMain,
            ),
      background == null
          ? null
          : ApiBackgroundRecordingConfig(
              notificationTitle: background.notificationTitle,
              notificationText: background.notificationText,
              notificationIcon: background.notificationIcon,
            ),
    ),
    onSuccess: const DuetRecording(),
  );

  @override
  Future<void> pauseRecording() =>
      _runCommand(_hostApi.pauseRecording, onSuccess: const DuetPaused());

  @override
  Future<void> resumeRecording() =>
      _runCommand(_hostApi.resumeRecording, onSuccess: const DuetRecording());

  @override
  Future<void> stopRecording() =>
      _runCommand(_hostApi.stopRecording, onSuccess: const DuetPreviewing());

  @override
  Future<void> stopPreview() =>
      _runCommand(_hostApi.stopPreview, onSuccess: const DuetInitialized());

  @override
  Future<void> dispose() async {
    try {
      await _hostApi.disposeCamera();
    } finally {
      _analysisSuspendWhenIdle = false;
      _analysisSuspended = false;
      _setState(const DuetUninitialized());
      if (_flutterApiSetUp) {
        DuetMediaFlutterApi.setUp(
          null,
          messageChannelSuffix: _messageChannelSuffix,
        );
        _flutterApiSetUp = false;
      }
    }
  }

  @override
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) => _hostApi.takePicture(cameraId, jpegQuality, flash.name);

  @override
  Future<void> startAutoCapture(DuetPhotoCaptureConfig config) =>
      _hostApi.startAutoCapture(config.toApi());

  @override
  Future<void> stopAutoCapture() => _hostApi.stopAutoCapture();

  @override
  Future<void> startFrameAnalysis([
    DuetFrameAnalysisConfig config = const DuetFrameAnalysisConfig(),
  ]) async {
    _ensureFlutterApiSetUp();
    // Remembered so idle-suspension can tell "nobody is watching" from
    // "nobody is watching but the platform still acts on detections".
    _analysisHasSideEffects = config.hasAutoActions;
    _analysisSuspendWhenIdle = config.suspendWhenIdle;
    _analysisSuspended = false;
    await _hostApi.startFrameAnalysis(config.toApi());
    await _syncAnalysisSuspension();
  }

  /// True when the active analysis configuration triggers platform-side
  /// actions, which must keep running whether or not Dart is listening.
  bool _analysisHasSideEffects = false;
  bool _analysisSuspendWhenIdle = false;
  bool _analysisSuspended = false;

  /// Suspends analysis when nothing can observe it (no listener on
  /// [analysisStream] and no auto-actions) and resumes on subscribe.
  ///
  /// A rejected host call is logged and rolls the cached flag back, so the
  /// next listener change retries instead of failing unhandled.
  Future<void> _syncAnalysisSuspension() async {
    if (!_analysisSuspendWhenIdle) return;
    final idle =
        !(_analysisController?.hasListener ?? false) &&
        !_analysisHasSideEffects;
    if (idle == _analysisSuspended) return;
    _analysisSuspended = idle;
    try {
      await setAnalysisSuspended(suspended: idle);
    } on PlatformException catch (e) {
      if (_analysisSuspended == idle) _analysisSuspended = !idle;
      debugPrint(
        'duet_media: setAnalysisSuspended($idle) failed: '
        '${e.message ?? e.code}',
      );
    }
  }

  @override
  Future<void> setAnalysisSuspended({required bool suspended}) =>
      _hostApi.setAnalysisSuspended(suspended);

  @override
  Future<String> saveToGallery(
    String filePath, {
    String? album,
    double? latitude,
    double? longitude,
  }) => _hostApi.saveToGallery(filePath, album, latitude, longitude);

  @override
  Future<void> setDetectionModel(String modelPath) async {
    await _hostApi.setDetectionModel(modelPath);
  }

  @override
  Future<void> stopFrameAnalysis() async {
    await _hostApi.stopFrameAnalysis();
    _analysisSuspendWhenIdle = false;
    _analysisSuspended = false;
  }

  @override
  Future<void> startStreaming([
    DuetStreamConfig config = const DuetStreamConfig(),
  ]) async {
    _ensureFlutterApiSetUp();
    await _hostApi.startStreaming(config.toApi());
  }

  @override
  Future<void> stopStreaming() => _hostApi.stopStreaming();

  @override
  Future<void> setTorch(bool enabled, {String? cameraId}) =>
      _hostApi.setTorch(enabled, cameraId);

  @override
  Future<void> setZoom(double zoom, {String? cameraId, Duration? ramp}) =>
      _hostApi.setZoom(zoom, cameraId, ramp?.inMilliseconds);

  @override
  Future<void> setFocusPoint(Offset? point, {String? cameraId}) =>
      _hostApi.setFocusPoint(point?.dx, point?.dy, cameraId);

  @override
  Future<void> setExposurePoint(Offset? point, {String? cameraId}) =>
      _hostApi.setExposurePoint(point?.dx, point?.dy, cameraId);

  @override
  Future<void> setExposureOffset(double offset, {String? cameraId}) =>
      _hostApi.setExposureOffset(offset, cameraId);

  @override
  Future<void> setFocusMode(DuetFocusMode mode, {String? cameraId}) =>
      _hostApi.setFocusMode(mode.name, cameraId);

  @override
  Future<void> setExposureMode(DuetExposureMode mode, {String? cameraId}) =>
      _hostApi.setExposureMode(mode.name, cameraId);

  @override
  Stream<DuetStreamFrame> get streamFrameStream {
    _ensureFlutterApiSetUp();
    return _streamFrames.stream;
  }

  @override
  Stream<int> get deviceRotationStream {
    _ensureFlutterApiSetUp();
    return _rotation.stream;
  }

  @override
  Stream<DuetAnalysisResult> get analysisStream {
    _ensureFlutterApiSetUp();
    return _analysis.stream;
  }
}

extension on DuetFrameAnalysisConfig {
  /// Maps to the Pigeon config. [DuetFrameAnalysisConfig.allowedObjects]
  /// maps every entry — including [DuetDetectedObject.unknown], whose
  /// classId (-1) matches no real detection — so `{unknown}` becomes
  /// `[-1]` (accept nothing) rather than `[]` (accept everything).
  ApiFrameAnalysisConfig toApi() => ApiFrameAnalysisConfig(
    skipFrames: skipFrames,
    enableHumanDetection: enableHumanDetection,
    motionThreshold: motionThreshold,
    motionDeadZone: motionDeadZone,
    modelPath: modelPath,
    detectionThreshold: detectionThreshold,
    actions: actions.toApi(),
    classActions: perClassActions.entries
        .map(
          (e) => ApiClassActionOverride(
            classId: e.key.classId,
            actions: e.value.toApi(),
          ),
        )
        .toList(),
    debounceMs: debounce.inMilliseconds,
    stream: stream.toApi(),
    camera: camera == null
        ? null
        : ApiDetectionCamera.values.byName(camera!.name),
    allowedClassIds: allowedObjects.map((o) => o.classId).toList(),
    consecutiveHits: consecutiveHits,
    preferredDelegate: preferredDelegate,
    analysisLoadTarget: analysisLoadTarget,
    lowLightThreshold: lowLightThreshold,
    maxDetections: maxDetections,
    analysisThreads: analysisThreads,
    modelOnMotionOnly: modelOnMotionOnly,
    modelKeepAliveMs: modelKeepAlive.inMilliseconds,
    powerProfile: powerProfile?.name,
    analysisDutyOnMs: analysisDutyCycle?.on.inMilliseconds,
    analysisDutyOffMs: analysisDutyCycle?.off.inMilliseconds,
  );
}

extension on DuetStreamConfig {
  ApiStreamConfig toApi() => ApiStreamConfig(
    fps: fps,
    jpegQuality: jpegQuality,
    maxWidth: maxWidth,
    durationMs: duration?.inMilliseconds,
    camera: camera == null
        ? null
        : ApiDetectionCamera.values.byName(camera!.name),
    live: live?.toApi(),
  );
}

extension on DuetLiveFrameSettings {
  ApiLiveFrameConfig toApi() => ApiLiveFrameConfig(
    longEdge: size.longEdge,
    maxWidth: size.maxWidth,
    maxHeight: size.maxHeight,
    aspectRatio: aspectRatio.widthOverHeight,
    jpegQuality: jpegQuality,
  );
}

extension on DuetDetectionActions {
  ApiDetectionActionConfig toApi() => ApiDetectionActionConfig(
    takePhoto: takePhoto,
    startRecording: startRecording,
    startStreaming: startStreaming,
    photoOutputDirectory: photoOutputDirectory,
    videoOutputDirectory: videoOutputDirectory,
    recordingDurationMs: recordingDuration?.inMilliseconds,
    photoJpegQuality: photoJpegQuality,
    photoIntervalMs: photoInterval?.inMilliseconds,
    maxRecordingDurationMs: maxRecordingDuration?.inMilliseconds,
    videoBitrate: videoBitrate,
  );
}

extension on ApiAnalysisResult {
  DuetAnalysisResult toModel() => DuetAnalysisResult(
    motionDetected: motionDetected,
    changePercentage: changePercentage,
    humanDetected: humanDetected,
    humanConfidence: humanConfidence,
    objectDetected: objectDetected,
    objectType: DuetDetectedObject.fromClassId(objectClassId),
    objectScore: objectScore,
    lensDirection: lensDirection != null
        ? DuetLensDirection.values.byName(lensDirection!.name)
        : null,
    cameraId: cameraId,
    luminance: luminance,
    isLowLight: lowLight ?? false,
    detections: detections
        ?.map(
          (d) => DuetDetectionBox(
            object: DuetDetectedObject.fromClassId(d.classId),
            score: d.score,
            ymin: d.ymin,
            xmin: d.xmin,
            ymax: d.ymax,
            xmax: d.xmax,
          ),
        )
        .toList(),
  );
}

extension on ApiStreamFrame {
  DuetStreamFrame toModel() => DuetStreamFrame(
    jpegBytes: jpegBytes,
    width: width,
    height: height,
    rotationDegrees: rotationDegrees ?? 0,
    cameraId: cameraId,
    timestamp: timestampMs != null
        ? DateTime.fromMillisecondsSinceEpoch(timestampMs!)
        : null,
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    droppedFrames: droppedFrames ?? 0,
  );
}

/// Receives events from the native side via Pigeon FlutterApi and forwards
/// them to the owning [MethodChannelDuetMedia], which holds the (lazily
/// (re)created) stream controllers and the authoritative session state.
class _DuetMediaFlutterApiHandler implements DuetMediaFlutterApi {
  _DuetMediaFlutterApiHandler(this._owner);

  final MethodChannelDuetMedia _owner;

  @override
  Future<void> onCaptureEvent(ApiCaptureEvent event) async {
    final model = event.toModel();
    // Unknown event types are logged and dropped in toModel().
    if (model != null) _owner._handleCaptureEvent(model);
  }

  @override
  Future<void> onAnalysisResult(ApiAnalysisResult result) async =>
      _owner._handleAnalysisResult(result.toModel());

  @override
  Future<void> onStreamFrame(ApiStreamFrame frame) async =>
      _owner._handleStreamFrame(frame.toModel());

  @override
  Future<void> onDeviceOrientationChanged(int displayRotationDegrees) async =>
      _owner._handleDeviceRotation(displayRotationDegrees);
}
