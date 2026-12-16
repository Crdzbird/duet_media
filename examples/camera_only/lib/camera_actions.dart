import 'dart:io';

import 'package:duet_media/camera.dart';
import 'package:duet_media/detection.dart';
import 'package:permission_handler/permission_handler.dart';

/// The calls to the plugin. Each one returns a message for the user.
final class CameraActions {
  factory CameraActions(DuetCameraController controller) = CameraActions._;

  CameraActions._(this._controller);

  final DuetCameraController _controller;

  /// Opens the back camera and shows it.
  Future<String> start() async {
    final granted = await [Permission.camera, Permission.microphone].request();
    if (granted[Permission.camera] != PermissionStatus.granted) {
      return 'Camera permission denied';
    }
    await _controller.start();
    return 'Previewing';
  }

  Future<String> takePhoto() async {
    final path = await _controller.takePicture();
    return 'Photo saved: ${_nameOf(path)}';
  }

  /// Starts a recording, or stops it and waits for the finished file.
  Future<String> toggleRecording() async {
    if (!_controller.value.isRecording) {
      await _controller.startRecording();
      return 'Recording...';
    }
    final video = await _controller.stopRecordingAndAwaitFile();
    final megabytes = File(video.filePath).lengthSync() / (1024 * 1024);
    return 'Recorded ${megabytes.toStringAsFixed(1)} MB: '
        '${_nameOf(video.filePath)}';
  }

  /// Changes to the other camera. The session stays open.
  Future<String> flip() async {
    await _controller.flipCamera();
    return 'Switched camera';
  }

  /// Starts or stops motion and human analysis.
  ///
  /// Without a `modelPath` the analysis is plain C++ and needs no model
  /// runtime, so it works in this app.
  Future<String> toggleMotionAnalysis() async {
    if (_controller.value.isAnalyzing) {
      await _controller.stopFrameAnalysis();
      return 'Analysis stopped';
    }
    await _controller.startFrameAnalysis(
      const DuetFrameAnalysisConfig(
        enableHumanDetection: true,
        motionThreshold: 0.02,
      ),
    );
    return 'Analyzing motion (no model)';
  }

  String _nameOf(String path) => path.split('/').last;
}
