import 'package:detection_demo/detection_readout_state.dart';
import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// What the detection sees, and what it costs.
final class DetectionReadout extends StatefulWidget {
  const factory DetectionReadout({
    required DuetCameraController controller,
    Key? key,
  }) = DetectionReadout._;

  const DetectionReadout._({required this.controller, super.key});

  final DuetCameraController controller;

  @override
  State<DetectionReadout> createState() => DetectionReadoutState();
}
