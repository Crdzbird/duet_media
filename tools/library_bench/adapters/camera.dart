import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:library_bench/camera_under_test.dart';

/// Creates the adapter. [onPreviewChanged] rebuilds the preview.
CameraUnderTest createCamera({required VoidCallback onPreviewChanged}) =>
    _CameraPluginCamera(onPreviewChanged);

final class _CameraPluginCamera implements CameraUnderTest {
  _CameraPluginCamera(this._onPreviewChanged);

  final VoidCallback _onPreviewChanged;
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];

  CameraController get _open => _controller!;

  @override
  bool get recordsVideo => true;

  @override
  Widget get preview {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.expand();
    }
    return CameraPreview(controller);
  }

  @override
  Future<void> open() async {
    _cameras = await availableCameras();
    final controller = _controller = CameraController(
      _facing(CameraLensDirection.back),
      ResolutionPreset.high,
    );
    await controller.initialize();
    _onPreviewChanged();
  }

  CameraDescription _facing(CameraLensDirection direction) =>
      _cameras.firstWhere((camera) => camera.lensDirection == direction);

  @override
  Future<List<int>> takePhoto() async =>
      (await _open.takePicture()).readAsBytes();

  @override
  Future<void> prepareVideo() => _open.prepareForVideoRecording();

  @override
  Future<void> startVideo() => _open.startVideoRecording();

  @override
  Future<String> stopVideo() async => (await _open.stopVideoRecording()).path;

  @override
  Future<void> switchToFront() =>
      _open.setDescription(_facing(CameraLensDirection.front));

  @override
  Future<void> close() async {
    final closing = _open;
    _controller = null;
    _onPreviewChanged();
    await closing.dispose();
  }
}
