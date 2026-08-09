import 'dart:async';
import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  // One listenable carries every lifecycle flag the UI renders
  // (recording/paused/previewing, texture ids, active camera, rotation,
  // tracked controls) — the hand-rolled booleans this page used to keep
  // are gone. The raw facade stays available as [_media] for the
  // benchmark and the streams the controller does not wrap.
  final _controller = DuetCameraController();
  DuetMedia get _media => _controller.media;

  // Queried at startup, BEFORE any session exists — the benchmark and
  // mode building need camera ids pre-initialize (the controller only
  // snapshots capabilities during initialize()).
  DuetDeviceCapabilities? _capabilities;
  bool _isDualMode = false;

  /// Capture/record frame rate for single mode (F3.2). Toggled between 30
  /// and the active camera's reported ceiling by the fps chip.
  int _targetFps = 30;
  String _statusMessage = 'Tap "Initialize" to start';

  StreamSubscription<DuetCaptureEvent>? _eventSubscription;
  StreamSubscription<DuetAnalysisResult>? _analysisSubscription;
  StreamSubscription<DuetStreamFrame>? _frameSubscription;
  String? _modelPath;
  // Latest streamed frame per source camera — detection-triggered streaming
  // follows the camera that detected, so both can stream at once.
  final Map<String, DuetStreamFrame> _lastFrames = {};
  String? _frontCameraId;
  String? _backCameraId;
  DuetDetectionCamera _detectionCamera = DuetDetectionCamera.back;
  // Detection actions are freely combinable; streaming-only by default.
  bool _actionPhoto = false;
  bool _actionRecord = false;
  bool _actionStream = true;
  bool _isSwitchingCamera = false;
  int _frameCount = 0;
  // Poster frame of the most recent recording (F3.5), shown as a small
  // preview — the visual check for composited layouts (F3.1).
  String? _lastVideoThumbPath;

  // Command preferences for the next photo/recording (UI state, not
  // lifecycle — the controller tracks what was APPLIED, these choose
  // what to ask for next).
  DuetFlashMode _flashMode = DuetFlashMode.off;
  bool _recHevc = false;
  bool _recMediaCodecEngine = false;
  bool _recTimelapse8x = false;
  bool _recComposite = false;

  // AE/AF lock badge state, driven by DuetCameraPreview.onLockChanged.
  bool _aeAfLocked = false;

  // Exposure slider drag value (committed on drag end).
  double? _evDragValue;

  // Perf overlay (roadmap P0): 1 Hz polling of the plugin's always-on
  // analysis counters while enabled.
  bool _showPerf = false;
  List<DuetCameraPerfStats> _perfStats = const [];
  Timer? _perfTimer;

  /// Scripted benchmark (roadmap P0.3): runs fixed scenarios and dumps a
  /// machine-readable report to the log (`DUET_BENCH|` lines). Each
  /// startFrameAnalysis creates fresh analyzers, so counters are
  /// per-scenario. Run from the idle state; leaves the session disposed.
  Future<void> _runBenchmark() async {
    final caps = _capabilities;
    // The benchmark drives the raw facade directly (fixed scenarios, its
    // own init/dispose), so the controller must be fully idle — a
    // controller-initialized session would be torn down under it.
    if (_controller.value.isInitialized ||
        caps == null ||
        caps.cameras.isEmpty) {
      _setStatus('Benchmark needs idle state + cameras');
      return;
    }
    if (!await _requestPermissions()) return;
    _setStatus('Benchmark running…');
    final b = StringBuffer();
    final back = caps.cameras.firstWhere(
      (c) => c.lensDirection == DuetLensDirection.back,
      orElse: () => caps.cameras.first,
    );
    final front = caps.cameras
        .where((c) => c.lensDirection == DuetLensDirection.front)
        .firstOrNull;
    String? model;
    try {
      model = await _modelFile();
    } on Exception catch (e) {
      b.writeln('model_unavailable: $e');
    }

    Future<void> sample(String name) async {
      await Future<void>.delayed(const Duration(seconds: 10));
      for (final s in await _media.getPerfStats()) {
        b.writeln(
          '$name cam=${s.cameraId} '
          'fps=${s.analyzedFps.toStringAsFixed(1)} '
          'drop=${(s.droppedRatio * 100).toStringAsFixed(1)}% '
          'copy=${s.stagingCopyUs.toStringAsFixed(0)}us '
          'analyze=${s.nativeAnalysisUs.toStringAsFixed(0)}us '
          'n=${s.analyzedFrames} dg=${s.activeDelegate ?? '-'} '
          'skip=${s.effectiveSkipFrames ?? '-'}',
        );
      }
    }

    Future<int> timed(Future<void> Function() op) async {
      final t0 = DateTime.now();
      await op();
      return DateTime.now().difference(t0).inMilliseconds;
    }

    try {
      final initMs = await timed(
        () async => _media.initialize(
          mode: SingleCameraMode(cameraId: back.id),
        ),
      );
      b
        ..writeln('init_single_ms=$initMs')
        ..writeln('start_preview_ms=${await timed(_media.startPreview)}');
      await _media.startFrameAnalysis(
        const DuetFrameAnalysisConfig(
          skipFrames: 1,
          enableHumanDetection: true,
        ),
      );
      await sample('motion_human_skip1');
      await _media.stopFrameAnalysis();
      if (model != null) {
        final m = model;
        await _media.startFrameAnalysis(
          DuetFrameAnalysisConfig(modelPath: m, skipFrames: 1),
        );
        await sample('model_skip1');
        await _media.stopFrameAnalysis();
        // Delegate A/B (P2.2): the auto ladder above vs each pinned rung,
        // same scene, so `dg=` + `analyze=` decide the ladder order.
        for (final delegate in ['nnapi', 'xnnpack', 'cpu']) {
          await _media.startFrameAnalysis(
            DuetFrameAnalysisConfig(
              modelPath: m,
              skipFrames: 1,
              preferredDelegate: delegate,
            ),
          );
          await sample('model_skip1_$delegate');
          await _media.stopFrameAnalysis();
        }
        // Adaptive cadence (P2.4): floor 1, target 30% busy — watch `skip=`
        // settle above 1 while fps drops accordingly.
        await _media.startFrameAnalysis(
          DuetFrameAnalysisConfig(
            modelPath: m,
            skipFrames: 1,
            analysisLoadTarget: 0.3,
          ),
        );
        await sample('model_adaptive_t30');
        await _media.stopFrameAnalysis();
        await _media.startFrameAnalysis(
          DuetFrameAnalysisConfig(modelPath: m, skipFrames: 1),
        );
        await _media.startStreaming();
        await sample('model_stream_skip1');
        await _media.stopStreaming();
        await _media.stopFrameAnalysis();
        await _media.startFrameAnalysis(
          DuetFrameAnalysisConfig(modelPath: m, skipFrames: 1),
        );
        await _media.startRecording();
        await sample('model_record_skip1');
        await _media.stopRecording();
        await _media.stopFrameAnalysis();
      }
      // Recording-engine A/B (P3.4 spike): a 5 s clip per engine at the
      // same bitrate — comparable size, stop latency (stop call ->
      // videoFileReady) and thumbnail presence per engine.
      for (final engine in DuetRecordingEngine.values) {
        final ready = Completer<VideoFileReady>();
        final sub = _media.captureEventStream.listen((e) {
          if (e is VideoFileReady && !ready.isCompleted) ready.complete(e);
        });
        try {
          await _media.startRecording(
            videoBitrate: 4000000,
            audioEnabled: false,
            engine: engine,
          );
          await Future<void>.delayed(const Duration(seconds: 5));
          final stopT0 = DateTime.now();
          await _media.stopRecording();
          final event = await ready.future.timeout(const Duration(seconds: 10));
          final stopMs = DateTime.now().difference(stopT0).inMilliseconds;
          final bytes = File(event.filePath).lengthSync();
          b.writeln(
            'rec_engine=${engine.name} bytes=$bytes '
            'stopLatencyMs=$stopMs thumb=${event.thumbnailPath != null}',
          );
        } on Exception catch (e) {
          b.writeln('rec_engine=${engine.name} ERROR: $e');
        } finally {
          await sub.cancel();
        }
      }
      // Timelapse (F3.2): 8 s of wall time at 8x per engine — a valid
      // clip should finalize at ~1 s (durationMs appears in logcat via
      // the thumbnail step's diagnostic).
      for (final engine in DuetRecordingEngine.values) {
        final ready = Completer<VideoFileReady>();
        final sub = _media.captureEventStream.listen((e) {
          if (e is VideoFileReady && !ready.isCompleted) ready.complete(e);
        });
        try {
          await _media.startRecording(
            videoBitrate: 4000000,
            engine: engine,
            timelapseSpeed: 8,
          );
          await Future<void>.delayed(const Duration(seconds: 8));
          await _media.stopRecording();
          final event = await ready.future.timeout(const Duration(seconds: 10));
          final bytes = File(event.filePath).lengthSync();
          b.writeln(
            'rec_timelapse8x_${engine.name} bytes=$bytes '
            'thumb=${event.thumbnailPath != null}',
          );
        } on Exception catch (e) {
          b.writeln('rec_timelapse8x_${engine.name} ERROR: $e');
        } finally {
          await sub.cancel();
        }
      }
      if (front != null) {
        b
          ..writeln(
            'switch_to_front_ms='
            '${await timed(() => _media.switchCamera(front.id))}',
          )
          ..writeln(
            'switch_to_back_ms='
            '${await timed(() => _media.switchCamera(back.id))}',
          );
      }
      await _media.stopPreview();
      await _media.dispose();
      if (caps.supportsDualCamera && front != null && model != null) {
        final m = model;
        b.writeln(
          'init_dual_ms=${await timed(() async => _media.initialize(
            mode: DualCameraMode(
              frontCameraId: front.id,
              backCameraId: back.id,
            ),
            primaryResolution: const DuetResolutionConfig(
              preset: DuetResolutionPreset.hd720,
            ),
            secondaryResolution: const DuetResolutionConfig(
              preset: DuetResolutionPreset.hd720,
            ),
          ))}',
        );
        await _media.startPreview();
        await _media.startFrameAnalysis(
          DuetFrameAnalysisConfig(
            modelPath: m,
            skipFrames: 1,
            camera: DuetDetectionCamera.both,
          ),
        );
        await sample('dual_model_both_skip1');
        await _media.stopFrameAnalysis();
        // Composited dual recording (F3.1): 6 s PiP clip — ONE file, one
        // videoFileReady; the thumbnail preview shows the layout.
        {
          final ready = Completer<VideoFileReady>();
          final sub = _media.captureEventStream.listen((e) {
            if (e is VideoFileReady && !ready.isCompleted) ready.complete(e);
          });
          try {
            await _media.startRecording(
              videoBitrate: 6000000,
              audioEnabled: false,
              composite: const DuetCompositeConfig(),
            );
            await Future<void>.delayed(const Duration(seconds: 6));
            await _media.stopRecording();
            final event = await ready.future.timeout(
              const Duration(seconds: 10),
            );
            final bytes = File(event.filePath).lengthSync();
            b.writeln(
              'rec_composite_pip bytes=$bytes '
              'thumb=${event.thumbnailPath != null}',
            );
          } on Exception catch (e) {
            b.writeln('rec_composite_pip ERROR: $e');
          } finally {
            await sub.cancel();
          }
        }
        await _media.stopPreview();
        await _media.dispose();
      }
    } on Exception catch (e) {
      b.writeln('ERROR: $e');
    }
    debugPrint('==DUET_BENCH_START==');
    for (final line in b.toString().split('\n')) {
      debugPrint('DUET_BENCH| $line');
    }
    debugPrint('==DUET_BENCH_END==');
    _setStatus('Benchmark done — report in logcat');
  }

  void _togglePerfOverlay() {
    setState(() => _showPerf = !_showPerf);
    _perfTimer?.cancel();
    _perfTimer = null;
    if (_showPerf) {
      _perfTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
        try {
          final stats = await _media.getPerfStats();
          if (mounted && _showPerf) setState(() => _perfStats = stats);
        } on Exception {
          // Stats are best-effort; keep the overlay quiet on errors.
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_queryCapabilities());
  }

  /// Rotation keeping a camera's preview upright at the current display
  /// rotation (from the controller's value). Front cameras compensate in
  /// the opposite direction.
  int _uprightRotation(int sensorOrientation, {bool front = false}) {
    final display = _controller.value.deviceRotationDegrees;
    return front
        ? (sensorOrientation + display) % 360
        : (sensorOrientation - display + 360) % 360;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_eventSubscription?.cancel());
    unawaited(_analysisSubscription?.cancel());
    unawaited(_frameSubscription?.cancel());
    _perfTimer?.cancel();
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.isPreviewing) return;
    switch (state) {
      // `inactive` is transient (rotation, permission dialogs, shade pulls)
      // — tearing the preview down there causes pointless restarts.
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(_controller.stopPreview());
        // Any active stream dies with the preview — drop the thumbnails so a
        // stale frame doesn't linger after resume.
        setState(() {
          _lastFrames.clear();
          _frameCount = 0;
        });
      case AppLifecycleState.resumed:
        unawaited(_controller.startPreview());
    }
  }

  Future<void> _queryCapabilities() async {
    try {
      final caps = await _media.queryDeviceCapabilities();
      setState(() {
        _capabilities = caps;
        _frontCameraId = caps.cameras
            .where((c) => c.lensDirection == DuetLensDirection.front)
            .firstOrNull
            ?.id;
        _backCameraId = caps.cameras
            .where((c) => c.lensDirection == DuetLensDirection.back)
            .firstOrNull
            ?.id;
        _statusMessage =
            '${caps.cameras.length} camera(s) found'
            '${caps.supportsDualCamera ? ' — dual supported' : ''}';
      });
    } on Exception catch (e) {
      _setStatus('Error: $e');
    }
  }

  Future<bool> _requestPermissions() async {
    // permission_handler has no macOS implementation; on macOS the OS
    // prompts on first capture-device use (the plugin requests access via
    // AVCaptureDevice), so skip the plugin calls entirely.
    if (Platform.isMacOS) return true;
    final camera = await Permission.camera.request();
    final microphone = await Permission.microphone.request();
    if (!camera.isGranted || !microphone.isGranted) {
      _setStatus('Camera/microphone permission denied');
      return false;
    }
    return true;
  }

  Future<void> _initialize() async {
    final caps = _capabilities;
    if (caps == null || caps.cameras.isEmpty) {
      _setStatus('No cameras available');
      return;
    }

    if (!await _requestPermissions()) return;

    try {
      final mode = _buildCameraMode(caps);
      // High-fps (F3.2): 60 applies only in single mode — dual mode is
      // already hardware-bound at 30. The camera's reported maxFps caps
      // the request so a device without 60 keeps its native cadence.
      final resolution = _isDualMode
          ? const DuetResolutionConfig(preset: DuetResolutionPreset.hd720)
          : DuetResolutionConfig(fps: _targetFps);

      // The controller snapshots capabilities/texture ids/active camera
      // into its value and starts mirroring the platform streams.
      await _controller.initialize(
        mode: mode,
        primaryResolution: resolution,
        secondaryResolution: _isDualMode ? resolution : null,
      );

      _listenToEvents();
      _setStatus(_isDualMode ? 'Dual mode ready' : 'Single mode ready');
    } on Exception catch (e) {
      _setStatus('Init error: $e');
    }
  }

  DuetCameraMode _buildCameraMode(DuetDeviceCapabilities caps) {
    if (_isDualMode && caps.supportsDualCamera) {
      final front = caps.cameras.firstWhere(
        (c) => c.lensDirection == DuetLensDirection.front,
      );
      final back = caps.cameras.firstWhere(
        (c) => c.lensDirection == DuetLensDirection.back,
      );
      return DualCameraMode(
        frontCameraId: front.id,
        backCameraId: back.id,
      );
    }
    final camera = caps.cameras.firstWhere(
      (c) => c.lensDirection == DuetLensDirection.back,
      orElse: () => caps.cameras.first,
    );
    return SingleCameraMode(cameraId: camera.id);
  }

  /// Flips a single-mode session between the front and back cameras in
  /// place — texture and preview survive, no re-initialize. Detection and
  /// streaming stop natively on switch (their config is lens-specific).
  ///
  /// The transition is veiled: the texture's frame source and the Dart-side
  /// mirror/rotation transform cannot change atomically (the sensors differ
  /// by 180°), so without a cover one mismatched frame renders upside-down.
  /// The plugin resolves the future only once the new camera's frames are
  /// flowing; the veil lifts one frame after the new transform painted.
  Future<void> _switchCamera() async {
    final target = _controller.value.activeCameraId == _backCameraId
        ? _frontCameraId
        : _backCameraId;
    if (target == null || _isSwitchingCamera) return;
    setState(() => _isSwitchingCamera = true);
    try {
      // The controller retargets activeCamera and drops the lens-specific
      // analysis/streaming flags itself.
      await _controller.switchCamera(target);
      if (!mounted) return;
      setState(() {
        _lastFrames.clear();
        _frameCount = 0;
        _statusMessage =
            'Switched to ${target == _frontCameraId ? 'front' : 'back'} camera';
      });
      // Lift the veil only after the frame carrying the new transform has
      // painted, so the mismatch window is never visible.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _isSwitchingCamera = false);
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _isSwitchingCamera = false);
      _setStatus('Switch error: $e');
    }
  }

  /// Capabilities entry for [id] (null when capabilities are not loaded).
  DuetCameraDescription? _cameraInfo(String? id) =>
      _capabilities?.cameras.where((c) => c.id == id).firstOrNull;

  void _listenToEvents() {
    unawaited(_eventSubscription?.cancel());
    _eventSubscription = _media.captureEventStream.listen((event) {
      switch (event) {
        case VideoFileReady(
          :final filePath,
          :final cameraId,
          :final thumbnailPath,
        ):
          if (thumbnailPath != null) {
            setState(() => _lastVideoThumbPath = thumbnailPath);
          }
          _setStatus('Video saved (cam $cameraId): $filePath');
        case PhotoCaptured(:final filePath, :final cameraId):
          _setStatus('Photo (cam $cameraId): $filePath');
        case StateChanged(:final stateName):
          _setStatus('State: $stateName');
        case CaptureError(:final message, :final code):
          _setStatus('Error [$code]: $message');
        case CaptureInfo(:final message):
          _setStatus('Info: $message');
      }
    });
  }

  Future<void> _startPreview() async {
    try {
      // isPreviewing lands via the native state stream — no local flag.
      await _controller.startPreview();
      _setStatus('Previewing');
    } on Exception catch (e) {
      _setStatus('Preview error: $e');
    }
  }

  Future<void> _startRecording() async {
    try {
      // Recording flags derive from the native state stream — a
      // max-duration or thermal auto-stop updates the UI exactly like a
      // manual stop, with no bookkeeping here.
      await _controller.startRecording(
        codec: _recHevc ? DuetVideoCodec.hevc : DuetVideoCodec.h264,
        engine: _recMediaCodecEngine
            ? DuetRecordingEngine.mediaCodec
            : DuetRecordingEngine.mediaRecorder,
        timelapseSpeed: _recTimelapse8x ? 8 : null,
        composite: _recComposite && _isDualMode
            ? const DuetCompositeConfig()
            : null,
      );
      _setStatus('Recording...');
    } on Exception catch (e) {
      _setStatus('Record error: $e');
    }
  }

  Future<void> _pauseResumeRecording() async {
    try {
      if (_controller.value.isPaused) {
        await _controller.resumeRecording();
      } else {
        await _controller.pauseRecording();
      }
    } on Exception catch (e) {
      _setStatus('Pause/resume error: $e');
    }
  }

  Future<void> _stopRecording() async {
    try {
      await _controller.stopRecording();
      _setStatus('Stopped — check events for file path');
    } on Exception catch (e) {
      _setStatus('Stop error: $e');
    }
  }

  Future<void> _takePicture() async {
    try {
      final path = await _controller.takePicture(flash: _flashMode);
      _setStatus('Photo: $path');
    } on Exception catch (e) {
      _setStatus('Photo error: $e');
    }
  }

  /// One-shot smooth-zoom demo (F1.2): ramps to 3x and back over 800 ms
  /// each way, targeting the primary camera.
  Future<void> _demoSmoothZoom() async {
    try {
      final target = _controller.value.zoom > 1.5 ? 1.0 : 3.0;
      await _controller.setZoom(
        target,
        ramp: const Duration(milliseconds: 800),
      );
      _setStatus('Ramping zoom to ${target.toStringAsFixed(0)}x…');
    } on Exception catch (e) {
      _setStatus('Zoom error: $e');
    }
  }

  /// EfficientDet-Lite0 object-detection model (int8, with metadata).
  ///
  /// Model by The TensorFlow Authors, licensed under Apache-2.0 —
  /// originally published as
  /// `tfhub.dev/tensorflow/lite-model/efficientdet/lite0/detection/metadata/1`
  /// and mirrored by TensorFlow at download.tensorflow.org.
  static const _modelUrl =
      'https://storage.googleapis.com/download.tensorflow.org/models/tflite/'
      'task_library/object_detection/android/'
      'lite-model_efficientdet_lite0_detection_metadata_1.tflite';

  /// Downloads the TFLite model on first use (≈4.4 MB) and returns its
  /// path — native loads the model from a file, not an asset.
  Future<String> _modelFile() async {
    final cached = _modelPath;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/efficientdet_lite0.tflite');
    if (!file.existsSync()) {
      await _downloadModel(file);
    }
    _modelPath = file.path;
    return file.path;
  }

  /// Streams [_modelUrl] to `<file>.part`, reporting progress in the status
  /// line, then atomically renames it so a failed download never leaves a
  /// half-written model behind.
  Future<void> _downloadModel(File file) async {
    _setStatus('Downloading detection model…');
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(_modelUrl));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException(
          'Model download failed: HTTP ${response.statusCode}',
          uri: Uri.parse(_modelUrl),
        );
      }
      final total = response.contentLength;
      final partFile = File('${file.path}.part');
      final sink = partFile.openWrite();
      var received = 0;
      var lastPercent = -1;
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final percent = (received * 100) ~/ total;
            if (percent != lastPercent) {
              lastPercent = percent;
              _setStatus('Downloading detection model… $percent%');
            }
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      await partFile.rename(file.path);
      _setStatus('Detection model ready');
    } finally {
      client.close();
    }
  }

  void _ensureFrameListener() {
    _frameSubscription ??= _media.streamFrameStream.listen((frame) {
      if (!mounted) return;
      setState(() {
        _lastFrames[frame.cameraId ?? ''] = frame;
        _frameCount++;
      });
    });
  }

  /// Manual streaming of both cameras at once — frames arrive tagged with
  /// their cameraId, ready to forward anywhere (gRPC, sockets, …).
  Future<void> _toggleManualStream() async {
    try {
      if (_controller.value.isStreaming) {
        await _controller.stopStreaming();
        if (!mounted) return;
        setState(() {
          _lastFrames.clear();
          _frameCount = 0;
          _statusMessage = 'Manual stream off';
        });
        return;
      }
      _ensureFrameListener();
      // Default duration (null) streams until stopStreaming.
      await _controller.startStreaming(
        const DuetStreamConfig(camera: DuetDetectionCamera.both),
      );
      _setStatus('Streaming both cameras…');
    } on Exception catch (e) {
      _setStatus('Stream error: $e');
    }
  }

  Future<void> _toggleDetection() async {
    try {
      if (_controller.value.isAnalyzing) {
        await _controller.stopFrameAnalysis();
        await _controller.stopStreaming();
        if (!mounted) return;
        setState(() {
          _lastFrames.clear();
          _frameCount = 0;
          _statusMessage = 'Detection off';
        });
        return;
      }
      final model = await _modelFile();
      _analysisSubscription ??= _media.analysisStream.listen((r) {
        final lens = r.lensDirection != null
            ? ' [${r.lensDirection!.name}]'
            : '';
        if (r.objectDetected) {
          _setStatus(
            'Detected: ${r.objectType.label} '
            '(${(r.objectScore * 100).toStringAsFixed(0)}%)$lens',
          );
        } else if (r.isLowLight) {
          _setStatus(
            'Low light$lens — detection unreliable '
            '(${((r.luminance ?? 0) * 100).toStringAsFixed(0)}% brightness)',
          );
        }
      });
      _ensureFrameListener();
      // On detection, stream JPEG frames (shown as a thumbnail overlay);
      // each new detection extends the streaming window. Person-only
      // allowlist plus 3 consecutive hits suppresses the model's one-frame
      // misclassifications (EfficientDet-Lite0 happily calls an earbud a
      // mouse at ~50%); the higher threshold then keeps precision sane.
      await _controller.startFrameAnalysis(
        DuetFrameAnalysisConfig(
          modelPath: model,
          detectionThreshold: 0.55,
          actions: DuetDetectionActions(
            takePhoto: _actionPhoto,
            startRecording: _actionRecord,
            startStreaming: _actionStream,
            recordingDuration: const Duration(seconds: 10),
          ),
          debounce: const Duration(seconds: 2),
          stream: const DuetStreamConfig(duration: Duration(seconds: 5)),
          camera: _detectionCamera,
          allowedObjects: const {DuetDetectedObject.person},
          consecutiveHits: 3,
        ),
      );
      _setStatus('Detecting…');
    } on Exception catch (e) {
      _setStatus('Detection error: $e');
    }
  }

  Future<void> _stopPreview() async {
    try {
      await _controller.stopPreview();
      _setStatus('Stopped');
    } on Exception catch (e) {
      _setStatus('Stop preview error: $e');
    }
  }

  /// Saves the most recent recording into the device gallery (F3.4).
  /// The thumbnail path is `<video>.thumb.jpg`, so the video path is the
  /// thumbnail's without that suffix.
  Future<void> _saveLastVideoToGallery() async {
    final thumb = _lastVideoThumbPath;
    if (thumb == null) return;
    final videoPath = thumb.replaceAll(RegExp(r'\.thumb\.jpg$'), '');
    try {
      final id = await _controller.saveToGallery(videoPath);
      _setStatus('Saved to gallery: $id');
    } on Exception catch (e) {
      _setStatus('Gallery save error: $e');
    }
  }

  void _setStatus(String msg) {
    if (mounted) setState(() => _statusMessage = msg);
  }

  @override
  Widget build(BuildContext context) {
    // One listenable drives every rebuild: lifecycle flags, texture ids,
    // rotation and tracked controls all come from the controller value.
    return ValueListenableBuilder<DuetCameraValue>(
      valueListenable: _controller,
      builder: (context, value, _) => _buildScaffold(value),
    );
  }

  Widget _buildScaffold(DuetCameraValue value) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('DuetMedia'),
        actions: [
          if (!value.isPreviewing)
            IconButton(
              tooltip: 'Run scripted benchmark',
              icon: const Icon(Icons.science),
              onPressed: _runBenchmark,
            ),
          IconButton(
            tooltip: 'Performance overlay',
            icon: Icon(
              Icons.speed,
              color: _showPerf ? Colors.greenAccent : null,
            ),
            onPressed: _togglePerfOverlay,
          ),
          if (value.isPreviewing)
            IconButton(
              tooltip: 'Toggle person/object detection',
              icon: Icon(
                value.isAnalyzing ? Icons.sensors : Icons.sensors_off,
                color: value.isAnalyzing ? Colors.greenAccent : null,
              ),
              onPressed: _toggleDetection,
            ),
          IconButton(
            tooltip: 'Manual stream (both cameras)',
            icon: Icon(
              value.isStreaming ? Icons.cast_connected : Icons.cast,
            ),
            onPressed: value.isPreviewing ? _toggleManualStream : null,
          ),
          PopupMenuButton<String>(
            enabled: !value.isAnalyzing,
            tooltip: 'Detection actions',
            icon: const Icon(Icons.bolt),
            onSelected: (key) => setState(() {
              switch (key) {
                case 'photo':
                  _actionPhoto = !_actionPhoto;
                case 'record':
                  _actionRecord = !_actionRecord;
                case 'stream':
                  _actionStream = !_actionStream;
              }
            }),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: 'photo',
                checked: _actionPhoto,
                child: const Text('Take photo'),
              ),
              CheckedPopupMenuItem(
                value: 'record',
                checked: _actionRecord,
                child: const Text('Record video'),
              ),
              CheckedPopupMenuItem(
                value: 'stream',
                checked: _actionStream,
                child: const Text('Stream frames'),
              ),
            ],
          ),
          PopupMenuButton<DuetDetectionCamera>(
            initialValue: _detectionCamera,
            enabled: !value.isAnalyzing,
            tooltip: 'Detection camera',
            icon: Icon(
              switch (_detectionCamera) {
                DuetDetectionCamera.back => Icons.camera_rear,
                DuetDetectionCamera.front => Icons.camera_front,
                DuetDetectionCamera.both => Icons.cameraswitch,
              },
            ),
            onSelected: (v) => setState(() => _detectionCamera = v),
            itemBuilder: (_) => DuetDetectionCamera.values
                .map((c) => PopupMenuItem(value: c, child: Text(c.name)))
                .toList(),
          ),
          if (_capabilities?.supportsDualCamera ?? false)
            _DualModeToggle(
              isDualMode: _isDualMode,
              enabled: !value.isPreviewing,
              onChanged: (v) => setState(() => _isDualMode = v),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _buildPreviewArea(value),
                if (_aeAfLocked && value.isPreviewing)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade700,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'AE/AF LOCK',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                // Covers the front/back switch: fades in instantly on tap,
                // fades out once the new camera's frames render with the
                // matching transform.
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _isSwitchingCamera ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    child: const ColoredBox(
                      color: Colors.black,
                      child: Center(
                        child: Icon(
                          Icons.cameraswitch,
                          size: 48,
                          color: Colors.white24,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_showPerf)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        _perfStats.isEmpty
                            ? 'perf: no analysis running'
                            : _perfStats
                                  .map(
                                    (s) {
                                      final fps = s.analyzedFps.toStringAsFixed(
                                        1,
                                      );
                                      final drop = (s.droppedRatio * 100)
                                          .toStringAsFixed(0);
                                      final copy = (s.stagingCopyUs / 1000)
                                          .toStringAsFixed(1);
                                      final analyze =
                                          (s.nativeAnalysisUs / 1000)
                                              .toStringAsFixed(1);
                                      return 'cam ${s.cameraId}: ${fps}fps '
                                          'drop $drop% copy ${copy}ms '
                                          'analyze ${analyze}ms';
                                    },
                                  )
                                  .join('\n'),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.greenAccent,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                if (_lastFrames.isNotEmpty)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final frame in _lastFrames.values)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _StreamThumbnail(
                              frame: frame,
                              frameCount: _frameCount,
                              rotationDegrees: _uprightRotation(
                                frame.rotationDegrees,
                                front: frame.cameraId == _frontCameraId,
                              ),
                              caption: frame.cameraId == _frontCameraId
                                  ? 'front'
                                  : 'back',
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (_lastVideoThumbPath != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(
                      File(_lastVideoThumbPath!),
                      key: ValueKey(_lastVideoThumbPath),
                      height: 72,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Last recording poster frame',
                      style: TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Save to gallery',
                    icon: const Icon(Icons.save_alt, size: 16),
                    onPressed: _saveLastVideoToGallery,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => setState(() => _lastVideoThumbPath = null),
                  ),
                ],
              ),
            ),
          _StatusBar(message: _statusMessage),
          _buildControls(value),
        ],
      ),
    );
  }

  /// Interactive preview for one camera: pinch-to-zoom (clamped to the
  /// camera's real range from capabilities), tap-to-focus with a focus
  /// ring, double-tap zoom reset, and a live detection-box overlay fed by
  /// the analysis stream filtered to this camera.
  Widget _interactivePreview({
    required DuetTextureIds ids,
    required DuetPreviewCamera camera,
    required String? cameraId,
    required bool front,
    String? label,
  }) {
    final info = _cameraInfo(cameraId);
    final sensorOrientation =
        info?.sensorOrientation ??
        (camera == DuetPreviewCamera.primary
            ? ids.primaryOrientation
            : ids.secondaryOrientation);
    Widget preview = DuetCameraPreview(
      media: _media,
      textureIds: ids,
      camera: camera,
      // Dual-mode gestures must reach the right lens; single mode's null
      // targets the (only) primary camera even after a switch.
      cameraId: camera == DuetPreviewCamera.secondary ? cameraId : null,
      rotationDegrees: _uprightRotation(sensorOrientation, front: front),
      mirror: front,
      maxZoom: info?.maxZoom ?? 8.0,
      onZoomChanged: (z) => _setStatus('Zoom ${z.toStringAsFixed(1)}x'),
      // Long-press locks AE/AF at the pressed point (F1.3); the badge in
      // the preview stack reflects it.
      onLockChanged: (locked) => setState(() => _aeAfLocked = locked),
      overlay: DuetDetectionOverlay(
        results: _media.analysisStream.where(
          (r) => cameraId == null || r.cameraId == cameraId,
        ),
      ),
    );
    preview = Center(child: preview);
    if (label == null) return preview;
    return Stack(
      fit: StackFit.expand,
      children: [
        preview,
        Positioned(
          left: 8,
          top: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewArea(DuetCameraValue value) {
    final ids = value.textureIds;
    if (ids == null || !value.isPreviewing) {
      return const Center(
        child: Icon(Icons.videocam_off, size: 64, color: Colors.white24),
      );
    }

    if (ids.isDualCamera) {
      return Row(
        children: [
          Expanded(
            child: _interactivePreview(
              ids: ids,
              camera: DuetPreviewCamera.primary,
              cameraId: _backCameraId,
              front: false,
              label: 'Back',
            ),
          ),
          const VerticalDivider(width: 2),
          Expanded(
            child: _interactivePreview(
              ids: ids,
              camera: DuetPreviewCamera.secondary,
              cameraId: _frontCameraId,
              front: true,
              label: 'Front',
            ),
          ),
        ],
      );
    }

    return _interactivePreview(
      ids: ids,
      camera: DuetPreviewCamera.primary,
      cameraId: value.activeCameraId,
      front: value.activeCameraId == _frontCameraId,
    );
  }

  Widget _buildControls(DuetCameraValue value) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!value.isPreviewing) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: value.textureIds == null ? _initialize : null,
                    icon: const Icon(Icons.camera),
                    label: Text(_isDualMode ? 'Init Dual' : 'Init Single'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: value.textureIds != null ? _startPreview : null,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Preview'),
                  ),
                ],
              ),
              _buildFpsSelector(value),
            ] else ...[
              _buildExposureSlider(value),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  if (!value.isRecording) ...[
                    _ControlButton(
                      icon: Icons.fiber_manual_record,
                      color: Colors.red,
                      label: 'Record',
                      onPressed: _startRecording,
                    ),
                    _buildRecordOptions(),
                  ],
                  if (value.isRecording) ...[
                    _ControlButton(
                      icon: value.isPaused ? Icons.play_arrow : Icons.pause,
                      label: value.isPaused ? 'Resume' : 'Pause',
                      onPressed: _pauseResumeRecording,
                    ),
                    _ControlButton(
                      icon: Icons.stop,
                      color: Colors.red,
                      label: 'Stop',
                      onPressed: _stopRecording,
                    ),
                  ],
                  _ControlButton(
                    icon: Icons.camera_alt,
                    label: 'Photo',
                    onPressed: _takePicture,
                  ),
                  // One-shot flash for the NEXT photo (F1.4); torch-less
                  // cameras simply ignore it natively.
                  _ControlButton(
                    icon: switch (_flashMode) {
                      DuetFlashMode.off => Icons.flash_off,
                      DuetFlashMode.auto => Icons.flash_auto,
                      DuetFlashMode.always => Icons.flash_on,
                    },
                    label: 'Flash',
                    onPressed: () => setState(() {
                      _flashMode =
                          DuetFlashMode.values[(_flashMode.index + 1) %
                              DuetFlashMode.values.length];
                    }),
                  ),
                  _ControlButton(
                    icon: value.zoom > 1.5 ? Icons.zoom_out : Icons.zoom_in,
                    label: 'Ramp',
                    onPressed: _demoSmoothZoom,
                  ),
                  if (!_isDualMode &&
                      !value.isRecording &&
                      _frontCameraId != null &&
                      _backCameraId != null)
                    _ControlButton(
                      icon: Icons.cameraswitch,
                      label: 'Flip',
                      onPressed: _switchCamera,
                    ),
                  _ControlButton(
                    icon: Icons.close,
                    label: 'End',
                    onPressed: _stopPreview,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Exposure-compensation slider (F1.1), clamped to the active camera's
  /// reported EV range; hidden when the camera reports none.
  /// Frame-rate chips (F3.2), shown before initialize since fps is a
  /// session-creation knob. Offers 30 plus whatever ceiling the active
  /// camera reports (60 on most flagships); high-speed-only rates are
  /// surfaced as a caption because this plugin cannot record them.
  Widget _buildFpsSelector(DuetCameraValue value) {
    // Read from the startup capability query, not the controller value:
    // fps is a session-creation argument, so the chips must be usable
    // BEFORE initialize() runs.
    final cameras = _capabilities?.cameras;
    final camera = cameras == null || cameras.isEmpty
        ? null
        : cameras.firstWhere(
            (c) => c.id == (value.activeCameraId ?? _backCameraId),
            orElse: () => cameras.first,
          );
    final maxFps = camera?.maxFps ?? 30;
    final options = <int>{30, if (maxFps >= 60) 60}.toList()..sort();
    if (options.length < 2) return const SizedBox.shrink();
    final highSpeed = camera?.maxHighSpeedFps;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Capture fps'),
              for (final fps in options)
                ChoiceChip(
                  label: Text('$fps'),
                  selected: _targetFps == fps,
                  onSelected: _isDualMode
                      ? null
                      : (_) => setState(() => _targetFps = fps),
                ),
            ],
          ),
          if (highSpeed != null)
            Text(
              'device also has ${highSpeed}fps slow-motion '
              '(needs a high-speed session — not supported here)',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  Widget _buildExposureSlider(DuetCameraValue value) {
    final camera = value.activeCamera;
    final min = camera?.minExposureOffset;
    final max = camera?.maxExposureOffset;
    if (min == null || max == null || min >= max) {
      return const SizedBox.shrink();
    }
    final ev = (_evDragValue ?? value.exposureOffset).clamp(min, max);
    return Row(
      children: [
        const Icon(Icons.exposure, size: 16, color: Colors.white54),
        Expanded(
          child: Slider(
            value: ev,
            min: min,
            max: max,
            onChanged: (v) => setState(() => _evDragValue = v),
            // Commit once per drag — every tick would flood the channel.
            onChangeEnd: (v) async {
              setState(() => _evDragValue = null);
              try {
                await _controller.setExposureOffset(v);
                _setStatus('Exposure ${v.toStringAsFixed(1)} EV');
              } on Exception catch (e) {
                _setStatus('Exposure error: $e');
              }
            },
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '${ev >= 0 ? '+' : ''}${ev.toStringAsFixed(1)}',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ),
      ],
    );
  }

  /// Options applied to the NEXT recording: codec, engine, timelapse and
  /// (dual mode) composite layout.
  Widget _buildRecordOptions() {
    return PopupMenuButton<String>(
      tooltip: 'Recording options',
      icon: const Icon(Icons.tune, size: 20),
      onSelected: (key) => setState(() {
        switch (key) {
          case 'hevc':
            _recHevc = !_recHevc;
          case 'engine':
            _recMediaCodecEngine = !_recMediaCodecEngine;
          case 'timelapse':
            _recTimelapse8x = !_recTimelapse8x;
          case 'composite':
            _recComposite = !_recComposite;
        }
      }),
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          value: 'hevc',
          checked: _recHevc,
          child: const Text('HEVC codec'),
        ),
        CheckedPopupMenuItem(
          value: 'engine',
          checked: _recMediaCodecEngine,
          child: const Text('MediaCodec engine'),
        ),
        CheckedPopupMenuItem(
          value: 'timelapse',
          checked: _recTimelapse8x,
          child: const Text('Timelapse 8x'),
        ),
        if (_isDualMode)
          CheckedPopupMenuItem(
            value: 'composite',
            checked: _recComposite,
            child: const Text('Composite PiP'),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Presentation widgets
// ---------------------------------------------------------------------------

/// Live view of the detection-triggered JPEG stream: most recent frame
/// plus a running count, proving frames are crossing the channel.
class _StreamThumbnail extends StatelessWidget {
  const _StreamThumbnail({
    required this.frame,
    required this.frameCount,
    required this.rotationDegrees,
    this.caption,
  });

  final DuetStreamFrame frame;
  final int frameCount;

  /// Display-rotation-compensated rotation for upright rendering.
  final int rotationDegrees;

  /// Identifies the source camera when several streams run at once.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    // Fully bounded: a Positioned child gets unbounded constraints, so the
    // thumbnail sizes itself explicitly rather than relying on the image.
    return Container(
      width: 120,
      height: 140,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.greenAccent),
        borderRadius: BorderRadius.circular(4),
        color: Colors.black87,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Column(
          children: [
            Expanded(
              child: RotatedBox(
                quarterTurns: rotationDegrees ~/ 90,
                child: Image.memory(
                  frame.jpegBytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
            Container(
              color: Colors.black54,
              padding: const EdgeInsets.symmetric(vertical: 2),
              alignment: Alignment.center,
              child: Text(
                caption != null
                    ? 'LIVE $frameCount · $caption'
                    : 'LIVE $frameCount',
                style: const TextStyle(fontSize: 10, color: Colors.greenAccent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.black26,
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodySmall,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _DualModeToggle extends StatelessWidget {
  const _DualModeToggle({
    required this.isDualMode,
    required this.enabled,
    required this.onChanged,
  });

  final bool isDualMode;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Dual',
          style: TextStyle(
            color: enabled ? null : Colors.white38,
          ),
        ),
        Switch(
          value: isDualMode,
          onChanged: enabled ? onChanged : null,
        ),
      ],
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: onPressed,
          icon: Icon(icon, color: color),
          iconSize: 32,
        ),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}
