// A camera app that DOES ship the detection runtime, and puts a model
// to work.
//
// The only difference from ../camera_only, in code, is a handful of
// lines here that pass a `modelPath`. The difference that actually
// matters is in pubspec.yaml: this app depends on `duet_media_detection`
// and so carries the ~4.4 MB TFLite runtime. Nothing is imported from
// that package — it has no Dart API. Adding it to the pubspec IS the
// whole integration.
//
// What this example shows that a camera-only app cannot:
//
//   * loading a model from a file path (never a bundled asset), with
//     the download deferred until detection is actually wanted;
//   * live bounding boxes over the preview, animated between analyzed
//     frames by the tracker;
//   * a class allowlist + consecutive-hit filter, so "a person, really"
//     is distinguishable from one noisy frame;
//   * auto-actions — the plugin taking a photo by itself on detection;
//   * the power profiles, which is where detection stops being a demo
//     and starts being something a battery has to survive;
//   * live perf numbers, so the cost is visible rather than assumed.
import 'dart:async';

import 'package:detection_demo/detection_model.dart';
import 'package:duet_media/camera.dart';
import 'package:duet_media/detection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

void main() => runApp(const DetectionApp());

/// Root of the detection demo.
class DetectionApp extends StatelessWidget {
  /// Creates the demo app.
  const DetectionApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'duet_media — detection',
    theme: ThemeData.dark(useMaterial3: true),
    home: const DetectionPage(),
  );
}

/// The single page of the demo.
class DetectionPage extends StatefulWidget {
  /// Creates the detection page.
  const DetectionPage({super.key});

  @override
  State<DetectionPage> createState() => _DetectionPageState();
}

class _DetectionPageState extends State<DetectionPage>
    with WidgetsBindingObserver {
  final _controller = DuetCameraController();
  late final DetectionModel _model = DetectionModel(
    onStatus: (m) => mounted ? setState(() => _status = m) : null,
  );

  StreamSubscription<CaptureError>? _errorSub;
  StreamSubscription<PhotoCaptured>? _photoSub;
  Timer? _perfTimer;

  String _status = 'Starting…';
  bool _hasRuntime = false;
  String? _modelPath;

  // Detection UI state.
  DuetPowerProfile _profile = DuetPowerProfile.balanced;
  bool _personOnly = true;
  bool _autoPhoto = false;
  int _detectionCount = 0;
  String _lastSeen = '—';
  int _autoPhotos = 0;
  DuetCameraPerfStats? _perf;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _perfTimer?.cancel();
    unawaited(_errorSub?.cancel());
    unawaited(_photoSub?.cancel());
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && !_controller.value.isRecording) {
      unawaited(_controller.stopPreview());
    } else if (state == AppLifecycleState.resumed &&
        _controller.value.isInitialized) {
      unawaited(_controller.startPreview());
    }
  }

  Future<void> _start() async {
    final granted = await [Permission.camera, Permission.microphone].request();
    if (granted[Permission.camera] != PermissionStatus.granted) {
      setState(() => _status = 'Camera permission denied');
      return;
    }

    // Read the capability BEFORE downloading a 4.4 MB model: in a build
    // without duet_media_detection this is false, and the download would
    // be wasted bandwidth for a load that cannot succeed.
    final capabilities = await _controller.media.queryDeviceCapabilities();

    _errorSub = _controller.media.errorStream.listen(
      (e) => setState(() => _status = 'Error: ${e.message}'),
    );
    // Auto-action photos arrive on the normal photo stream — they are not
    // a separate channel, so an app already handling photos gets them.
    _photoSub = _controller.media.photoStream.listen((_) {
      if (mounted) setState(() => _autoPhotos++);
    });

    try {
      await _controller.start();
      setState(() {
        _hasRuntime = capabilities.supportsObjectDetection;
        _status = _hasRuntime
            ? 'Previewing — start detection to load the model'
            : 'This build has no detection runtime '
                  '(add duet_media_detection)';
      });
    } on Object catch (e) {
      setState(() => _status = 'Failed to start: $e');
    }
  }

  /// Builds the analysis config from the current UI switches.
  ///
  /// Everything model-related is here; note the config is the same type
  /// the camera-only example uses for motion — a `modelPath` is what
  /// turns it into object detection.
  DuetFrameAnalysisConfig _config() => DuetFrameAnalysisConfig.forProfile(
    _profile,
    modelPath: _modelPath,
    // Only report people. The native side drops everything else before
    // it crosses the channel, so this is a cost saving as well as a
    // filter.
    allowedObjects: _personOnly ? {DuetDetectedObject.person} : {},
    // Two consecutive analyzed frames must agree before an action fires —
    // the cheapest defence against a single noisy inference.
    consecutiveHits: 2,
    detectionThreshold: 0.55,
    actions: _autoPhoto
        ? const DuetDetectionActions(takePhoto: true)
        : const DuetDetectionActions(),
    // Auto-actions repeat at most this often, however many frames detect.
    debounce: const Duration(seconds: 5),
  );

  Future<void> _toggleDetection() async {
    if (_controller.value.isAnalyzing) {
      await _controller.stopFrameAnalysis();
      _perfTimer?.cancel();
      setState(() {
        _detectionCount = 0;
        _status = 'Detection stopped';
      });
      return;
    }

    if (!_hasRuntime) {
      setState(
        () => _status = 'No runtime in this build — nothing to load a '
            'model into',
      );
      return;
    }

    // Downloaded on first use, cached afterwards. The model is NOT
    // bundled: native loads it from a path, so shipping it in the app
    // would cost every user the bytes whether or not they detect.
    _modelPath ??= await _model.path();

    _controller.media.detectionStream.listen((result) {
      if (!mounted) return;
      final boxes = result.detections ?? const <DuetDetectionBox>[];
      setState(() {
        _detectionCount = boxes.length;
        if (boxes.isNotEmpty) {
          final best = boxes.reduce((a, b) => a.score >= b.score ? a : b);
          _lastSeen =
              '${best.object.label} '
              '${(best.score * 100).toStringAsFixed(0)}%';
        }
      });
    });

    await _controller.startFrameAnalysis(_config());

    // Perf is a pull API, so poll it — it is an EMA, not an event.
    _perfTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      final stats = await _controller.media.getPerfStats();
      if (mounted && stats.isNotEmpty) setState(() => _perf = stats.first);
    });

    setState(() => _status = 'Detecting (${_profile.name})');
  }

  /// Applies a changed knob without stopping analysis.
  ///
  /// `startFrameAnalysis` on a running analyzer reconfigures it in place,
  /// so a profile change does not drop frames or reload the model.
  Future<void> _reconfigure() async {
    if (!_controller.value.isAnalyzing) return;
    await _controller.startFrameAnalysis(_config());
    setState(() => _status = 'Detecting (${_profile.name})');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('detection.dart — model at work')),
      body: ValueListenableBuilder<DuetCameraValue>(
        valueListenable: _controller,
        builder: (context, value, _) {
          final ids = value.textureIds;
          return Column(
            children: [
              Expanded(
                child: ids == null
                    ? Center(child: Text(_status))
                    : DuetCameraPreview(
                        media: _controller.media,
                        textureIds: ids,
                        // Boxes are painted in the preview's own
                        // coordinate space, so rotation and letterboxing
                        // are handled for you. The animated variant
                        // tracks boxes between analyzed frames, which
                        // matters at the 4-8 fps a power profile allows.
                        overlay: DuetAnimatedDetectionOverlay(
                          results: _controller.media.analysisStream,
                        ),
                      ),
              ),
              _DetectionPanel(
                hasRuntime: _hasRuntime,
                analyzing: value.isAnalyzing,
                detectionCount: _detectionCount,
                lastSeen: _lastSeen,
                autoPhotos: _autoPhotos,
                perf: _perf,
                profile: _profile,
                personOnly: _personOnly,
                autoPhoto: _autoPhoto,
                status: _status,
                onToggle: _toggleDetection,
                onProfile: (p) async {
                  setState(() => _profile = p);
                  await _reconfigure();
                },
                onPersonOnly: (v) async {
                  setState(() => _personOnly = v);
                  await _reconfigure();
                },
                onAutoPhoto: (v) async {
                  setState(() => _autoPhoto = v);
                  await _reconfigure();
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DetectionPanel extends StatelessWidget {
  const _DetectionPanel({
    required this.hasRuntime,
    required this.analyzing,
    required this.detectionCount,
    required this.lastSeen,
    required this.autoPhotos,
    required this.perf,
    required this.profile,
    required this.personOnly,
    required this.autoPhoto,
    required this.status,
    required this.onToggle,
    required this.onProfile,
    required this.onPersonOnly,
    required this.onAutoPhoto,
  });

  final bool hasRuntime;
  final bool analyzing;
  final int detectionCount;
  final String lastSeen;
  final int autoPhotos;
  final DuetCameraPerfStats? perf;
  final DuetPowerProfile profile;
  final bool personOnly;
  final bool autoPhoto;
  final String status;
  final VoidCallback onToggle;
  final ValueChanged<DuetPowerProfile> onProfile;
  final ValueChanged<bool> onPersonOnly;
  final ValueChanged<bool> onAutoPhoto;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  hasRuntime ? Icons.check_circle : Icons.error_outline,
                  size: 18,
                  color: hasRuntime ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'supportsObjectDetection = $hasRuntime',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: onToggle,
                  child: Text(analyzing ? 'Stop' : 'Detect'),
                ),
              ],
            ),
            const Divider(),
            Text(
              'boxes: $detectionCount    last: $lastSeen    '
              'auto-photos: $autoPhotos',
              style: const TextStyle(fontFamily: 'monospace'),
            ),
            if (perf != null)
              Text(
                'analysed ${perf!.analyzedFps.toStringAsFixed(1)} fps  '
                'inference '
                '${(perf!.nativeAnalysisUs / 1000).toStringAsFixed(0)} ms  '
                'delegate ${perf!.activeDelegate ?? "—"}  '
                'skip ${perf!.effectiveSkipFrames ?? "—"}',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
            const SizedBox(height: 8),
            // Power profile is the knob that decides whether detection is
            // something a phone can run for an hour. eco cuts analysis
            // CPU ~62% against performance, at a lower analysed cadence.
            SegmentedButton<DuetPowerProfile>(
              segments: const [
                ButtonSegment(
                  value: DuetPowerProfile.eco,
                  label: Text('eco'),
                ),
                ButtonSegment(
                  value: DuetPowerProfile.balanced,
                  label: Text('balanced'),
                ),
                ButtonSegment(
                  value: DuetPowerProfile.performance,
                  label: Text('perf'),
                ),
              ],
              selected: {profile},
              onSelectionChanged: (s) => onProfile(s.first),
            ),
            SwitchListTile(
              dense: true,
              value: personOnly,
              onChanged: onPersonOnly,
              title: const Text('People only'),
              subtitle: Text(
                'Filtered natively, so non-people never cross the channel',
                style: small,
              ),
            ),
            SwitchListTile(
              dense: true,
              value: autoPhoto,
              onChanged: onAutoPhoto,
              title: const Text('Auto-photo on detection'),
              subtitle: Text(
                'The plugin takes the photo itself, 5 s debounce, after '
                '2 consecutive hits',
                style: small,
              ),
            ),
            Text(status, style: small),
          ],
        ),
      ),
    );
  }
}
