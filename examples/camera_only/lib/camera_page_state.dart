import 'dart:async';

import 'package:camera_only/camera_actions.dart';
import 'package:camera_only/camera_buttons.dart';
import 'package:camera_only/camera_page.dart';
import 'package:camera_only/runtime_card.dart';
import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// Everything a camera page has to do: create a [DuetCameraController],
/// start it, show it with [DuetCameraView], and dispose it.
///
/// The [DuetCameraLifecycle] releases the camera while the app is hidden.
final class CameraPageState extends State<CameraPage> {
  final _controller = DuetCameraController();
  late final _lifecycle = DuetCameraLifecycle(controller: _controller);
  late final _actions = CameraActions(_controller);
  String _status = 'Starting...';

  @override
  void initState() {
    super.initState();
    _lifecycle.attach();
    unawaited(_run(_actions.start));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_controller.dispose());
    super.dispose();
  }

  /// Runs [action] and shows its message, or the reason it failed.
  Future<void> _run(Future<String> Function() action) async {
    _controller.clearError();
    final message = await _messageOf(action);
    if (mounted) setState(() => _status = message);
  }

  Future<String> _messageOf(Future<String> Function() action) async {
    try {
      return await action();
    } on Object catch (error) {
      return 'Failed: $error';
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Camera only')),
    body: ValueListenableBuilder(
      valueListenable: _controller,
      builder: (context, camera, _) => Column(
        children: [
          Expanded(
            child: Center(child: DuetCameraView(controller: _controller)),
          ),
          RuntimeCard(controller: _controller),
          CameraButtons(
            camera: camera,
            onPhoto: () => _run(_actions.takePhoto),
            onRecord: () => _run(_actions.toggleRecording),
            onFlip: () => _run(_actions.flip),
            onAnalysis: () => _run(_actions.toggleMotionAnalysis),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Text(camera.lastError?.message ?? _status),
          ),
        ],
      ),
    ),
  );
}
