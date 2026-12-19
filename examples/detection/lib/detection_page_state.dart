import 'package:detection_demo/detection_page.dart';
import 'package:detection_demo/detection_panel.dart';
import 'package:detection_demo/object_detector.dart';
import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the camera with a box around each object, and the panel below.
///
/// Giving [DuetCamera] an `analysis` is all it takes: it starts the detection,
/// draws the boxes, and starts it again when the camera is flipped.
final class DetectionPageState extends State<DetectionPage> {
  final _detector = ObjectDetector();

  @override
  void dispose() {
    _detector.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Object detection')),
    body: ListenableBuilder(
      listenable: _detector,
      builder: (context, _) => DuetCamera(
        analysis: _detector.analysis,
        builder: (context, controller) => Align(
          alignment: Alignment.bottomCenter,
          child: ColoredBox(
            color: Colors.black54,
            child: SafeArea(
              top: false,
              child: DetectionPanel(
                detector: _detector,
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
