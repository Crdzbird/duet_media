import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// Says whether this build can run a model, and shows the motion numbers that
/// work without one.
final class RuntimeLabel extends StatelessWidget {
  const factory RuntimeLabel({
    required DuetCameraController controller,
    Key? key,
  }) = RuntimeLabel._;

  const RuntimeLabel._({required this.controller, super.key});

  final DuetCameraController controller;

  @override
  Widget build(BuildContext context) {
    final camera = controller.value;
    final hasRuntime = camera.capabilities?.supportsObjectDetection ?? false;
    return Card(
      color: Colors.black54,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: StreamBuilder(
          stream: controller.analysisStream,
          builder: (context, results) {
            final change = results.data?.changePercentage;
            if (change == null || !camera.isAnalyzing) {
              return Text('Model runtime in this app: ${_yesNo(hasRuntime)}');
            }
            return Text('Motion: ${(change * 100).toStringAsFixed(1)}%');
          },
        ),
      ),
    );
  }

  String _yesNo(bool value) => value ? 'yes' : 'no';
}
