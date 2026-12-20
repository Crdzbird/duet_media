import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/extensions/duet_recording_state_checks.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show quietly;
import 'package:flutter/widgets.dart';

/// Releases the camera while the app is hidden and brings the preview
/// back when it returns, which is what every camera screen has to do and
/// what this plugin otherwise leaves to the app.
///
/// When the app is hidden:
/// - a recording started with a `background` configuration is left alone
///   (it is meant to keep running);
/// - any other recording is stopped first, so the clip is finalized
///   rather than cut off when the system takes the camera away;
/// - the preview is stopped.
///
/// When the app is resumed, the preview is started again if this helper
/// stopped it. Analysis and streaming are not restarted here; their
/// configuration belongs to the app.
///
/// ```dart
/// final lifecycle = DuetCameraLifecycle(controller: controller)..attach();
/// // ... in dispose():
/// lifecycle.dispose();
/// ```
///
/// Only the hidden and resumed transitions are acted on. The brief
/// inactive state (a rotation, a system dialog, the app switcher) leaves
/// the camera running.
final class DuetCameraLifecycle {
  /// Creates a helper for [controller]. Call [attach] to start observing.
  factory DuetCameraLifecycle({required DuetCameraController controller}) =
      DuetCameraLifecycle._;

  DuetCameraLifecycle._({required this.controller});

  /// The controller whose session follows the app lifecycle.
  final DuetCameraController controller;

  AppLifecycleListener? _listener;
  bool _stoppedPreview = false;

  /// Whether this helper is observing the app lifecycle.
  bool get isAttached => _listener != null;

  /// Starts observing. Idempotent.
  void attach() {
    _listener ??= AppLifecycleListener(onHide: suspend, onResume: resume);
  }

  /// Stops observing. Does not touch the controller.
  void dispose() {
    _listener?.dispose();
    _listener = null;
  }

  /// What happens when the app is hidden. Public so an app with its own
  /// lifecycle wiring can call it directly. Reads the platform's state
  /// rather than the controller's value, which trails it by one event
  /// delivery.
  Future<void> suspend() async {
    final state = controller.media.state;
    if (!state.isPreviewing || controller.isReplaced) return;
    if (state.isRecording && controller.keepsRecordingInBackground) return;
    _stoppedPreview = true;
    if (state.isRecording) await _attempt(controller.stopRecording);
    await _attempt(controller.stopPreview);
  }

  /// What happens when the app is resumed.
  Future<void> resume() async {
    if (!_stoppedPreview) return;
    _stoppedPreview = false;
    await _attempt(controller.startPreview);
  }

  /// A rejected command here must not escape into the framework's
  /// lifecycle dispatch; the controller's state stream reports where the
  /// session actually ended up.
  Future<void> _attempt(Future<void> Function() command) async {
    try {
      await quietly(command);
    } on Exception catch (_) {}
  }
}
