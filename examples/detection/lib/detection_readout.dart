import 'package:detection_demo/detection_readout_state.dart';
import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// What the detection sees, and what it costs.
final class DetectionReadout extends StatefulWidget {
  const factory DetectionReadout({
    required DuetMedia media,
    required bool isAnalyzing,
    Key? key,
  }) = DetectionReadout._;

  const DetectionReadout._({
    required this.media,
    required this.isAnalyzing,
    super.key,
  });

  final DuetMedia media;
  final bool isAnalyzing;

  @override
  State<DetectionReadout> createState() => DetectionReadoutState();
}
