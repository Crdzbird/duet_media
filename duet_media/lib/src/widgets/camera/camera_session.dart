import 'dart:async';

import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/duet_camera_lifecycle.dart';
import 'package:duet_media/src/duet_camera_recovery.dart';
import 'package:duet_media/src/widgets/camera/analysis_keeper.dart';
import 'package:duet_media/src/widgets/camera/duet_camera.dart';
import 'package:duet_media/src/widgets/camera/open_camera.dart';
import 'package:flutter/widgets.dart';

/// The camera behind a [DuetCamera], from opening it to closing it.
final class CameraSession {
  /// Creates the session of [screen], which [onChanged] builds again.
  factory CameraSession({
    required State<DuetCamera> screen,
    required VoidCallback onChanged,
  }) = CameraSession._;

  CameraSession._({required this.screen, required this.onChanged}) {
    controller.addListener(_onValue);
    _lifecycle.attach();
  }

  /// The state whose widget says what to open.
  final State<DuetCamera> screen;

  /// Called when [error] changes.
  final VoidCallback onChanged;

  /// Drives the camera.
  final controller = DuetCameraController();

  late final _lifecycle = DuetCameraLifecycle(controller: controller);
  late final _recovery = DuetCameraRecovery(
    controller: controller,
    onRecovered: _restartAnalysis,
    onGaveUp: _fail,
  );
  late final _analysis = AnalysisKeeper(controller);
  bool _isOpening = false;
  bool _wasReady = false;

  /// Why there is no picture, or null when nothing is wrong.
  Object? error;

  /// Opens the camera, also after it failed.
  Future<void> open() async {
    if (_isOpening) return;
    _isOpening = true;
    error = null;
    controller.clearError();
    try {
      await openCamera(controller, screen.widget);
    } on Object catch (error) {
      return _fail(error);
    } finally {
      _isOpening = false;
    }
    if (!screen.mounted) return;
    _recovery.start();
    _restartAnalysis();
    if (!_wasReady) screen.widget.onReady?.call(controller);
    _wasReady = true;
    onChanged();
  }

  /// Applies a changed analysis.
  void updateAnalysis() => unawaited(_analysis.follow(screen.widget.analysis));

  /// Closes the camera.
  Future<void> dispose() async {
    _lifecycle.dispose();
    _recovery.dispose();
    await controller.dispose();
  }

  void _restartAnalysis() {
    _analysis.forget();
    updateAnalysis();
  }

  void _onValue() {
    if (_isOpening) return;
    if (controller.isLeftBehind) return unawaited(open());
    updateAnalysis();
  }

  void _fail(Object reason) {
    if (!screen.mounted) return;
    error = reason;
    onChanged();
  }
}
