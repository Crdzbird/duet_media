import 'dart:async';
import 'dart:io';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:flutter/widgets.dart';
import 'package:library_bench/camera_under_test.dart';

/// Creates the adapter. [onPreviewChanged] rebuilds the preview.
CameraUnderTest createCamera({required VoidCallback onPreviewChanged}) =>
    _CamerawesomeCamera(onPreviewChanged);

/// This library opens the camera when its widget is built.
final class _CamerawesomeCamera implements CameraUnderTest {
  _CamerawesomeCamera(this._onPreviewChanged);

  final VoidCallback _onPreviewChanged;
  bool _isOpen = false;
  CameraState? _state;
  Completer<void> _changed = Completer<void>();

  @override
  bool get recordsVideo => true;

  @override
  Widget get preview {
    if (!_isOpen) return const SizedBox.expand();
    return CameraAwesomeBuilder.custom(
      saveConfig: SaveConfig.photoAndVideo(),
      sensorConfig: SensorConfig.single(
        sensor: Sensor.position(SensorPosition.back),
      ),
      builder: (state, preview) {
        _state = state;
        if (!_changed.isCompleted) _changed.complete();
        return const SizedBox.shrink();
      },
    );
  }

  Future<T> _waitFor<T extends CameraState>() async {
    while (_state is! T) {
      _changed = Completer<void>();
      await _changed.future;
    }
    return _state! as T;
  }

  @override
  Future<void> open() async {
    _isOpen = true;
    _onPreviewChanged();
    await _waitFor<PhotoCameraState>();
  }

  @override
  Future<List<int>> takePhoto() async {
    final request = await (await _waitFor<PhotoCameraState>()).takePhoto();
    return File(request.path!).readAsBytes();
  }

  @override
  Future<void> prepareVideo() async {
    _state!.setState(CaptureMode.video);
    await _waitFor<VideoCameraState>();
  }

  @override
  Future<void> startVideo() async {
    await (await _waitFor<VideoCameraState>()).startRecording();
  }

  @override
  Future<String> stopVideo() async {
    final recording = await _waitFor<VideoRecordingCameraState>();
    await recording.stopRecording();
    return recording.captureState!.captureRequest.path!;
  }

  @override
  Future<void> switchToFront() => _state!.switchCameraSensor();

  @override
  Future<void> close() async {
    _isOpen = false;
    _state = null;
    _onPreviewChanged();
    await WidgetsBinding.instance.endOfFrame;
  }
}
