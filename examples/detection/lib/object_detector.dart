import 'package:detection_demo/detection_model.dart';
import 'package:detection_demo/detection_settings.dart';
import 'package:duet_media/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Opens the camera, loads the model, and starts and stops the detection.
final class ObjectDetector extends ChangeNotifier {
  factory ObjectDetector(DuetCameraController controller) = ObjectDetector._;

  ObjectDetector._(this._controller);

  final DuetCameraController _controller;
  late final _model = DetectionModel(onStatus: _show);
  DetectionSettings _settings = const DetectionSettings();
  String _status = 'Starting...';
  bool _disposed = false;

  DetectionSettings get settings => _settings;

  /// A message for the user.
  String get status => _status;

  Future<void> openCamera() => _run(() async {
    final granted = await [Permission.camera, Permission.microphone].request();
    if (granted[Permission.camera] != PermissionStatus.granted) {
      return _show('Camera permission denied');
    }
    await _controller.start();
    _show('Previewing. Start detection to load the model.');
  });

  /// Starts or stops the detection. The model is downloaded on the first
  /// start, and only if this build can run one.
  Future<void> toggle() => _run(() async {
    if (_controller.value.isAnalyzing) {
      await _controller.stopFrameAnalysis();
      return _show('Detection stopped');
    }
    final capabilities = _controller.value.capabilities;
    if (!(capabilities?.supportsObjectDetection ?? false)) {
      return _show('No model runtime here: add duet_media_detection');
    }
    await _analyze();
  });

  /// Uses [settings] from now on. Starting a running analysis again only
  /// changes its configuration; the model stays loaded.
  Future<void> change(DetectionSettings settings) => _run(() async {
    _settings = settings;
    notifyListeners();
    if (_controller.value.isAnalyzing) await _analyze();
  });

  Future<void> _analyze() async {
    final path = await _model.path();
    if (_disposed) return;
    await _controller.startFrameAnalysis(_settings.toConfig(path));
    _show('Detecting (${_settings.profile.name})');
  }

  Future<void> _run(Future<void> Function() action) async {
    _controller.clearError();
    try {
      await action();
    } on Object catch (error) {
      _show('Failed: $error');
    }
  }

  void _show(String message) {
    if (_disposed) return;
    _status = message;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
