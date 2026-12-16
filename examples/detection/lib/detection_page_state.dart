import 'dart:async';

import 'package:detection_demo/detection_page.dart';
import 'package:detection_demo/detection_panel.dart';
import 'package:detection_demo/object_detector.dart';
import 'package:duet_media/camera.dart';
import 'package:duet_media/detection.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the camera with animated boxes over it, and the panel below.
///
/// The overlay moves the boxes smoothly between analyzed frames. This
/// matters because a power profile may analyze only a few frames per second.
final class DetectionPageState extends State<DetectionPage> {
  final _controller = DuetCameraController();
  late final _lifecycle = DuetCameraLifecycle(controller: _controller);
  late final _detector = ObjectDetector(_controller);

  @override
  void initState() {
    super.initState();
    _lifecycle.attach();
    unawaited(_detector.openCamera());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _detector.dispose();
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Object detection')),
    body: Column(
      children: [
        Expanded(
          child: Center(
            child: DuetCameraView(
              controller: _controller,
              overlay: DuetAnimatedDetectionOverlay(
                results: _controller.media.analysisStream,
              ),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([_controller, _detector]),
          builder: (context, _) => DetectionPanel(
            detector: _detector,
            camera: _controller.value,
            media: _controller.media,
          ),
        ),
      ],
    ),
  );
}
