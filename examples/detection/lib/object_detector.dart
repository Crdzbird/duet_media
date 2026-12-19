import 'package:detection_demo/detection_model.dart';
import 'package:detection_demo/detection_settings.dart';
import 'package:duet_media/detection.dart';
import 'package:flutter/foundation.dart';

/// Decides what the camera looks for: nothing, or the objects that the
/// settings name, once the model is there.
final class ObjectDetector extends ChangeNotifier {
  factory ObjectDetector() = ObjectDetector._;

  ObjectDetector._();

  late final _model = DetectionModel(onStatus: _show);
  DetectionSettings _settings = const DetectionSettings();
  String _status = 'Start the detection to load the model.';
  String? _modelPath;
  bool _disposed = false;

  DetectionSettings get settings => _settings;

  /// A message for the user.
  String get status => _status;

  /// What `DuetCamera` looks for, or null when the detection is off.
  DuetFrameAnalysisConfig? get analysis {
    final path = _modelPath;
    return path == null ? null : _settings.toConfig(path);
  }

  /// Starts or stops the detection. The model is downloaded on the first
  /// start.
  Future<void> toggle() async {
    if (_modelPath != null) {
      _modelPath = null;
      return _show('Detection stopped');
    }
    try {
      _modelPath = await _model.path();
      _show('Detecting');
    } on Exception catch (error) {
      _show('Failed: $error');
    }
  }

  /// Uses [settings] from now on. A running detection keeps its model.
  void change(DetectionSettings settings) {
    _settings = settings;
    notifyListeners();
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
