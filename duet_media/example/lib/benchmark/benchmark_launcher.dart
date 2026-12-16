import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/benchmark.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:duet_media_example/detection_model.dart';
import 'package:duet_media_example/setup/camera_permissions.dart';

/// Starts the benchmark behind the flask button.
final class BenchmarkLauncher {
  factory BenchmarkLauncher(
    DuetCameraController controller,
    StatusLine status,
    DetectionModel model,
  ) = BenchmarkLauncher._;

  BenchmarkLauncher._(this._controller, this._status, this._model);

  final DuetCameraController _controller;
  final StatusLine _status;
  final DetectionModel _model;

  /// The benchmark opens and closes sessions itself, so it does not start
  /// while the page has one.
  Future<void> run() => _status.guard('Benchmark error', () async {
    final media = _controller.media;
    final capabilities = await media.queryDeviceCapabilities();
    if (_controller.value.isInitialized || capabilities.cameras.isEmpty) {
      _status.value = 'Benchmark needs idle state + cameras';
      return;
    }
    if (!await requestCameraPermissions()) {
      _status.value = 'Camera/microphone permission denied';
      return;
    }
    await runBenchmark(
      media: media,
      capabilities: capabilities,
      modelFile: _model.path,
      onStatus: (message) => _status.value = message,
    );
  });
}
