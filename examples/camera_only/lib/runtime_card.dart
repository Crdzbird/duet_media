import 'package:duet_media/camera.dart';
import 'package:material_ui/material_ui.dart';

/// Shows that this build has no model runtime, and that motion analysis
/// works without it.
final class RuntimeCard extends StatelessWidget {
  const factory RuntimeCard({
    required DuetCameraController controller,
    Key? key,
  }) = RuntimeCard._;

  const RuntimeCard._({required this.controller, super.key});

  final DuetCameraController controller;

  /// [DuetMedia.analysisStream] has every analyzed frame. `detectionStream`
  /// would stay empty here: it has only frames in which a model found
  /// something.
  Widget _motion() => StreamBuilder(
    stream: controller.media.analysisStream,
    builder: (context, snapshot) {
      final result = snapshot.data;
      if (result == null || !controller.value.isAnalyzing) {
        return const Text('Analysis off. Start it to see motion numbers.');
      }
      final percent = (result.changePercentage * 100).toStringAsFixed(1);
      return Text('motion $percent% ${result.motionDetected ? 'MOTION' : ''}');
    },
  );

  @override
  Widget build(BuildContext context) {
    final capabilities = controller.value.capabilities;
    final hasRuntime = capabilities?.supportsObjectDetection ?? false;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      child: ListTile(
        leading: Icon(
          hasRuntime ? Icons.check_circle : Icons.remove_circle_outline,
          color: hasRuntime ? Colors.green : Colors.orange,
        ),
        title: Text('supportsObjectDetection = $hasRuntime'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              hasRuntime
                  ? 'Unexpected: this app does not depend on '
                        'duet_media_detection. Run "flutter clean".'
                  : 'No model runtime in this build, so the app is about '
                        '4.4 MB smaller. Motion, human and low-light '
                        'analysis still work.',
            ),
            _motion(),
          ],
        ),
      ),
    );
  }
}
