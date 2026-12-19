import 'dart:async';

import 'package:detection_demo/detection_readout.dart';
import 'package:duet_media/camera.dart';
import 'package:duet_media/detection.dart';
import 'package:material_ui/material_ui.dart';

/// Listens to the results and the photos, and reads the measurements once
/// per second, because the plugin does not send those as a stream.
final class DetectionReadoutState extends State<DetectionReadout> {
  late final StreamSubscription<DuetAnalysisResult> _results;
  late final StreamSubscription<PhotoCaptured> _photos;
  late final Timer _clock;

  int _boxes = 0;
  int _autoPhotos = 0;
  String _lastSeen = '-';
  DuetCameraPerfStats? _perf;

  bool get _isAnalyzing => widget.controller.value.isAnalyzing;

  @override
  void initState() {
    super.initState();
    _results = widget.controller.analysisStream.listen(_onResult);
    _photos = widget.controller.photoStream.listen(
      (_) => setState(() => _autoPhotos++),
    );
    const second = Duration(seconds: 1);
    _clock = Timer.periodic(second, (_) => unawaited(_readPerf()));
  }

  @override
  void dispose() {
    _clock.cancel();
    unawaited(_results.cancel());
    unawaited(_photos.cancel());
    super.dispose();
  }

  void _onResult(DuetAnalysisResult result) => setState(() {
    _boxes = result.detections?.length ?? 0;
    if (!result.objectDetected) return;
    final score = (result.objectScore * 100).toStringAsFixed(0);
    _lastSeen = '${result.objectType.label} $score%';
  });

  /// A failed read keeps the previous numbers.
  Future<void> _readPerf() async {
    if (!_isAnalyzing) return;
    try {
      final stats = await widget.controller.getPerfStats();
      if (mounted) setState(() => _perf = stats.firstOrNull);
    } on Exception catch (_) {}
  }

  String _describe(DuetCameraPerfStats perf) {
    final milliseconds = (perf.nativeAnalysisUs / 1000).toStringAsFixed(0);
    return 'analyzed ${perf.analyzedFps.toStringAsFixed(1)} fps  '
        'inference $milliseconds ms  '
        'delegate ${perf.activeDelegate ?? '-'}  '
        'skip ${perf.effectiveSkipFrames ?? '-'}';
  }

  @override
  Widget build(BuildContext context) {
    final perf = _perf;
    return Column(
      children: [
        Text(
          'boxes: ${_isAnalyzing ? _boxes : 0}    last: $_lastSeen    '
          'auto-photos: $_autoPhotos',
        ),
        if (perf != null)
          Text(_describe(perf), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
      ],
    );
  }
}
