import 'dart:io';

import 'package:duet_media/duet_media.dart';
import 'package:flutter/widgets.dart';
import 'package:library_bench/camera_under_test.dart';

/// Creates the adapter. [onPreviewChanged] rebuilds the preview.
CameraUnderTest createCamera({required VoidCallback onPreviewChanged}) =>
    _DuetMediaCamera(onPreviewChanged);

final class _DuetMediaCamera implements CameraUnderTest {
  _DuetMediaCamera(this._onPreviewChanged);

  final VoidCallback _onPreviewChanged;
  DuetCameraController? _controller;

  DuetCameraController get _open => _controller!;

  @override
  bool get recordsVideo => true;

  @override
  Widget get preview {
    final controller = _controller;
    if (controller == null) return const SizedBox.expand();
    return DuetCameraView(controller: controller);
  }

  @override
  Future<void> open() async {
    final controller = _controller = DuetCameraController();
    final found = await controller.media.queryDeviceCapabilities();
    await controller.initialize(
      mode: SingleCameraMode(cameraId: found.backCamera!.id),
      primaryResolution: const DuetResolutionConfig(
        preset: DuetResolutionPreset.hd720,
      ),
    );
    _onPreviewChanged();
    await controller.startPreview();
  }

  @override
  Future<List<int>> takePhoto() async =>
      File(await _open.takePicture()).readAsBytes();

  @override
  Future<void> prepareVideo() async {}

  @override
  Future<void> startVideo() => _open.startRecording();

  @override
  Future<String> stopVideo() async =>
      (await _open.stopRecordingAndAwaitFile()).filePath;

  @override
  Future<void> switchToFront() => _open.flipCamera();

  @override
  Future<void> close() async {
    await _open.dispose();
    _controller = null;
    _onPreviewChanged();
  }
}
