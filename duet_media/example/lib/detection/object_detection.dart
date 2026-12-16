import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:duet_media_example/detection/analysis_summary.dart';
import 'package:duet_media_example/detection_model.dart';

/// Looks for people in the camera picture and acts when it sees one. The
/// value is the configuration of the next start.
final class ObjectDetection extends SafeNotifier<DuetFrameAnalysisConfig> {
  factory ObjectDetection(
    DuetCameraController controller,
    StatusLine status,
    DetectionModel model,
  ) = ObjectDetection._;

  ObjectDetection._(this._controller, this._status, this._model)
    : super(_people);

  /// Reports people only, and only after three analyzed frames in a row
  /// agree. A small model is easily wrong about a single frame.
  ///
  /// Each detection keeps the JPEG stream open for another five seconds.
  static const _people = DuetFrameAnalysisConfig(
    detectionThreshold: 0.55,
    allowedObjects: {DuetDetectedObject.person},
    consecutiveHits: 3,
    debounce: Duration(seconds: 2),
    stream: DuetStreamConfig(duration: Duration(seconds: 5)),
    actions: DuetDetectionActions(
      startStreaming: true,
      recordingDuration: Duration(seconds: 10),
    ),
  );

  final DuetCameraController _controller;
  final StatusLine _status;
  final DetectionModel _model;
  StreamSubscription<DuetAnalysisResult>? _results;

  Future<void> toggle() => _status.guard(
    'Detection error',
    _controller.value.isAnalyzing ? _stop : _start,
  );

  /// The first start downloads the model, so the page may be closed before
  /// the path is known.
  Future<void> _start() async {
    final path = await _model.path();
    if (isDisposed) return;
    await _results?.cancel();
    _results = _controller.media.analysisStream.listen(_onResult);
    await _controller.startFrameAnalysis(value.copyWith(modelPath: () => path));
    _status.value = 'Detecting...';
  }

  /// Also ends a stream that a detection started.
  Future<void> _stop() async {
    await _results?.cancel();
    _results = null;
    await _controller.stopFrameAnalysis();
    await _controller.stopStreaming();
    _status.value = 'Detection off';
  }

  /// Loads a model into the running analysis. If that fails, the previous
  /// model stays in use.
  Future<void> swapModel() => _status.guard('Model swap failed', () async {
    await _controller.setDetectionModel(await _model.path());
    _status.value = 'Model swapped';
  });

  void _onResult(DuetAnalysisResult result) {
    final summary = result.summary;
    if (summary != null) _status.value = summary;
  }

  @override
  void dispose() {
    unawaited(_results?.cancel());
    super.dispose();
  }
}
