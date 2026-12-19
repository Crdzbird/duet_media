import 'package:duet_media/src/controller/capture_error_of.dart';
import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Keeps an analysis running on the camera in use.
///
/// Native code stops the analysis when the camera changes, so this starts it
/// again on the new one.
final class AnalysisKeeper {
  /// Creates a keeper for the analysis of [controller].
  factory AnalysisKeeper(DuetCameraController controller) = AnalysisKeeper._;

  AnalysisKeeper._(this._controller);

  final DuetCameraController _controller;
  DuetFrameAnalysisConfig? _running;
  String? _cameraId;

  /// Starts everything again with the next [follow], for a new session.
  void forget() {
    _running = null;
    _cameraId = null;
  }

  /// Runs the analysis as [wanted], or stops it when that is null.
  Future<void> follow(DuetFrameAnalysisConfig? wanted) async {
    final camera = _controller.value;
    if (!camera.isPreviewing) return;
    if (wanted == _running && camera.activeCameraId == _cameraId) return;
    final wasRunning = _running != null;
    _running = wanted;
    _cameraId = camera.activeCameraId;
    try {
      if (wanted != null) return await _controller.startFrameAnalysis(wanted);
      if (wasRunning) await _controller.stopFrameAnalysis();
    } on Exception catch (error) {
      _controller.update(
        (value) => value.copyWith(lastError: captureErrorOf(error)),
      );
    }
  }
}
