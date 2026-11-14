// A camera app that does NOT ship the detection runtime.
//
// What makes this example what it is, is one line — an ABSENT one:
// pubspec.yaml has no `duet_media_detection` dependency, so the ~4.4 MB
// TFLite runtime is not in the binary. Everything else here is ordinary
// camera code.
//
// This example deliberately imports BOTH libraries, because the pair
// makes the distinction concrete:
//
//   camera.dart    — preview, photos, recording, controls
//   detection.dart — the analysis config and result types
//
// It imports detection.dart and still ships no runtime. **The import is
// not what shrinks your binary; the pubspec is.** Importing only
// camera.dart keeps autocomplete to the half you are working in and
// nothing more.
//
// The reason detection.dart is needed at all here is that
// DuetFrameAnalysisConfig lives in it — and frame analysis is NOT
// synonymous with a model. Motion, the human heuristic and low-light
// reporting are plain C++ in the platform packages; they never call
// TFLite, so they work perfectly in this build. The runtime card shows
// exactly that: `supportsObjectDetection` stays false while live motion
// numbers tick.
import 'dart:async';
import 'dart:io';

import 'package:duet_media/camera.dart';
import 'package:duet_media/detection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

void main() => runApp(const CameraOnlyApp());

/// Root of the camera-only demo.
class CameraOnlyApp extends StatelessWidget {
  /// Creates the demo app.
  const CameraOnlyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'duet_media — camera only',
    theme: ThemeData.dark(useMaterial3: true),
    home: const CameraPage(),
  );
}

/// The single page of the demo.
class CameraPage extends StatefulWidget {
  /// Creates the camera page.
  const CameraPage({super.key});

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  // One controller drives the session and exposes every lifecycle flag
  // the UI renders, so this page keeps no booleans of its own.
  final _controller = DuetCameraController();

  StreamSubscription<CaptureError>? _errorSub;

  String _status = 'Starting…';
  bool _hasDetectionRuntime = false;
  String? _lastFile;

  // Motion analysis is available in this build — it is native C++ that
  // never calls TFLite. Kept as raw numbers rather than a chart to keep
  // the example about the packaging, not about drawing graphs.
  bool _analysing = false;
  double _motion = 0;
  bool _motionFlag = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_errorSub?.cancel());
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Release the camera while backgrounded; the plugin rebuilds the
    // preview surface on resume.
    if (state == AppLifecycleState.inactive && !_controller.value.isRecording) {
      unawaited(_controller.stopPreview());
    } else if (state == AppLifecycleState.resumed &&
        _controller.value.isInitialized) {
      unawaited(_controller.startPreview());
    }
  }

  Future<void> _start() async {
    final granted = await [
      Permission.camera,
      Permission.microphone,
    ].request();
    if (granted[Permission.camera] != PermissionStatus.granted) {
      setState(() => _status = 'Camera permission denied');
      return;
    }

    // Ask BEFORE opening a session: this is a property of the build, so
    // it is answerable immediately and does not need a camera.
    final capabilities = await _controller.media.queryDeviceCapabilities();

    _errorSub = _controller.media.errorStream.listen(
      (e) => setState(() => _status = 'Error: ${e.message}'),
    );

    try {
      await _controller.start();
      setState(() {
        _hasDetectionRuntime = capabilities.supportsObjectDetection;
        _status = 'Previewing';
      });
    } on Object catch (e) {
      setState(() => _status = 'Failed to start: $e');
    }
  }

  Future<void> _takePicture() async {
    try {
      final path = await _controller.takePicture();
      setState(() {
        _lastFile = path;
        _status = 'Photo saved';
      });
    } on Object catch (e) {
      setState(() => _status = 'Photo failed: $e');
    }
  }

  Future<void> _record() async {
    if (_controller.value.isRecording) {
      // stopRecording() only acks the stop — the file arrives later on
      // the event stream, so await the file itself.
      final video = await _controller.stopRecordingAndAwaitFile();
      setState(() {
        _lastFile = video.filePath;
        _status = 'Recorded ${_sizeOf(video.filePath)}';
      });
      return;
    }
    await _controller.startRecording();
    setState(() => _status = 'Recording…');
  }

  Future<void> _flip() async {
    final capabilities = _controller.value.capabilities;
    final current = _controller.value.activeCameraId;
    final front = capabilities?.frontCamera;
    final back = capabilities?.backCamera;
    if (front == null || back == null) {
      setState(() => _status = 'This device has only one camera');
      return;
    }
    // switchCamera keeps the texture alive — no black frame, no re-init.
    await _controller.switchCamera(current == back.id ? front.id : back.id);
    setState(() => _status = 'Switched camera');
  }

  /// Motion/human analysis with **no model path**.
  ///
  /// This is the part people assume needs the detection package. It does
  /// not: frame differencing and the human heuristic are plain C++ in
  /// duet_media_android / duet_media_ios, so they run in a build with no
  /// TFLite runtime at all. Give this config a `modelPath` and it would
  /// fail with `model_load_failed` — which is why the app reads
  /// `supportsObjectDetection` instead of trying.
  Future<void> _toggleAnalysis() async {
    if (_analysing) {
      await _controller.stopFrameAnalysis();
      setState(() {
        _analysing = false;
        _status = 'Analysis stopped';
      });
      return;
    }

    // detectionStream carries motion results too — a model only adds the
    // `objects` list to the same event.
    _controller.media.detectionStream.listen((result) {
      if (!mounted) return;
      setState(() {
        _motion = result.changePercentage;
        _motionFlag = result.motionDetected;
      });
    });

    await _controller.startFrameAnalysis(
      // No modelPath — nothing here reaches TFLite.
      const DuetFrameAnalysisConfig(
        enableHumanDetection: true,
        motionThreshold: 0.02,
      ),
    );
    setState(() {
      _analysing = true;
      _status = 'Analysing motion (no model)';
    });
  }

  String _sizeOf(String path) {
    final bytes = File(path).statSync().size;
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('camera.dart — no detection runtime')),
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
                        mirror:
                            value.activeCameraId ==
                            value.capabilities?.frontCamera?.id,
                      ),
              ),
              _RuntimeCard(
                hasRuntime: _hasDetectionRuntime,
                analysing: _analysing,
                motion: _motion,
                motionFlag: _motionFlag,
              ),
              _Controls(
                value: value,
                analysing: _analysing,
                status: _status,
                lastFile: _lastFile,
                onPicture: _takePicture,
                onRecord: _record,
                onFlip: _flip,
                onAnalysis: _toggleAnalysis,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Shows what this build can and cannot do, read from capabilities
/// rather than inferred from a failed model load.
class _RuntimeCard extends StatelessWidget {
  const _RuntimeCard({
    required this.hasRuntime,
    required this.analysing,
    required this.motion,
    required this.motionFlag,
  });

  final bool hasRuntime;
  final bool analysing;
  final double motion;
  final bool motionFlag;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  hasRuntime ? Icons.check_circle : Icons.remove_circle_outline,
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
              ],
            ),
            const SizedBox(height: 6),
            Text(
              hasRuntime
                  ? 'Unexpected here — this example omits '
                        'duet_media_detection, so the runtime should be '
                        'absent. Run `flutter clean`.'
                  : 'No TFLite runtime in this build, so model-backed '
                        'detection is unavailable and the app is ~4.4 MB '
                        'smaller. Motion, human and low-light analysis are '
                        'unaffected:',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Text(
              analysing
                  ? 'motion ${(motion * 100).toStringAsFixed(1)}%  '
                        '${motionFlag ? "— MOTION" : ""}'
                  : 'Analysis off — start it to see motion without a model.',
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.value,
    required this.analysing,
    required this.status,
    required this.lastFile,
    required this.onPicture,
    required this.onRecord,
    required this.onFlip,
    required this.onAnalysis,
  });

  final DuetCameraValue value;
  final bool analysing;
  final String status;
  final String? lastFile;
  final VoidCallback onPicture;
  final VoidCallback onRecord;
  final VoidCallback onFlip;
  final VoidCallback onAnalysis;

  @override
  Widget build(BuildContext context) {
    final ready = value.isInitialized;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: ready ? onPicture : null,
                icon: const Icon(Icons.photo_camera),
                label: const Text('Photo'),
              ),
              FilledButton.icon(
                onPressed: ready ? onRecord : null,
                icon: Icon(value.isRecording ? Icons.stop : Icons.videocam),
                label: Text(value.isRecording ? 'Stop' : 'Record'),
              ),
              OutlinedButton.icon(
                onPressed: ready ? onFlip : null,
                icon: const Icon(Icons.flip_camera_ios),
                label: const Text('Flip'),
              ),
              OutlinedButton.icon(
                onPressed: ready ? onAnalysis : null,
                icon: Icon(analysing ? Icons.motion_photos_off : Icons.sensors),
                label: Text(analysing ? 'Stop analysis' : 'Motion analysis'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(status, style: Theme.of(context).textTheme.bodySmall),
          if (lastFile != null)
            Text(
              lastFile!.split('/').last,
              style: Theme.of(context).textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}
