import 'dart:async';

import 'package:duet_media/src/widgets/camera/camera_picture.dart';
import 'package:duet_media/src/widgets/camera/camera_problem.dart';
import 'package:duet_media/src/widgets/camera/camera_session.dart';
import 'package:duet_media/src/widgets/camera/duet_camera.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetAnalysisResult;
import 'package:flutter/widgets.dart';

/// Shows the camera of a [DuetCamera], or why there is none.
final class DuetCameraState extends State<DuetCamera> {
  late final CameraSession _session;
  late final StreamSubscription<DuetAnalysisResult> _results;

  @override
  void initState() {
    super.initState();
    _session = CameraSession(screen: this, onChanged: () => setState(() {}));
    _results = _session.controller.analysisStream.listen(
      (result) => widget.onAnalysis?.call(result),
    );
    unawaited(_session.open());
  }

  @override
  void didUpdateWidget(DuetCamera oldWidget) {
    super.didUpdateWidget(oldWidget);
    _session.updateAnalysis();
  }

  @override
  void dispose() {
    unawaited(_results.cancel());
    unawaited(_session.dispose());
    super.dispose();
  }

  void _retry() {
    unawaited(_session.open());
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final error = _session.error;
    if (error != null) {
      return widget.errorBuilder?.call(context, error, _retry) ??
          CameraProblem(error: error, onRetry: _retry);
    }
    final controller = _session.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.value.isInitialized) return widget.placeholder;
        return Stack(
          fit: StackFit.expand,
          children: [
            CameraPicture(controller: controller, settings: widget),
            ?widget.builder?.call(context, controller),
          ],
        );
      },
    );
  }
}
