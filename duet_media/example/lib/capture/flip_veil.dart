import 'package:duet_media_example/capture/camera_flip.dart';
import 'package:material_ui/material_ui.dart';

/// Covers the preview while the camera is switched.
final class FlipVeil extends StatelessWidget {
  const factory FlipVeil({required CameraFlip flip, Key? key}) = FlipVeil._;

  const FlipVeil._({required this.flip, super.key});

  final CameraFlip flip;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder(
      valueListenable: flip,
      builder: (context, isFlipping, child) => AnimatedOpacity(
        opacity: isFlipping ? 1 : 0,
        duration: const Duration(milliseconds: 120),
        child: child,
      ),
      child: const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Icon(Icons.cameraswitch, size: 48, color: Colors.white24),
        ),
      ),
    ),
  );
}
