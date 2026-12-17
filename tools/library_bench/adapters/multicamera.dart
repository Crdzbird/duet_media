import 'package:flutter/widgets.dart';
import 'package:library_bench/camera_under_test.dart';
import 'package:multicamera/multicamera.dart';

/// Creates the adapter. [onPreviewChanged] rebuilds the preview.
CameraUnderTest createCamera({required VoidCallback onPreviewChanged}) =>
    _MulticameraCamera(onPreviewChanged);

/// This library takes photos but records no video.
final class _MulticameraCamera implements CameraUnderTest {
  _MulticameraCamera(this._onPreviewChanged);

  final VoidCallback _onPreviewChanged;
  Camera? _camera;

  Camera get _open => _camera!;

  @override
  bool get recordsVideo => false;

  @override
  Widget get preview {
    final camera = _camera;
    if (camera == null) return const SizedBox.expand();
    return CameraPreview(camera: camera);
  }

  @override
  Future<void> open() async {
    final camera = Camera(direction: CameraDirection.back);
    await camera.initialize();
    _camera = camera;
    _onPreviewChanged();
  }

  @override
  Future<List<int>> takePhoto() async => (await _open.captureImage())!;

  @override
  Future<void> prepareVideo() async {}

  @override
  Future<void> startVideo() => throw UnsupportedError('no video');

  @override
  Future<String> stopVideo() => throw UnsupportedError('no video');

  @override
  Future<void> switchToFront() async => _open.direction = CameraDirection.front;

  @override
  Future<void> close() async {
    final closing = _open;
    _camera = null;
    _onPreviewChanged();
    closing.dispose();
  }
}
