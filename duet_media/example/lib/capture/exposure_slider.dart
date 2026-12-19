import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/capture/exposure_control.dart';
import 'package:material_ui/material_ui.dart';

/// Exposure compensation within the range the camera reports. Hidden when
/// the camera reports no range.
final class ExposureSlider extends StatelessWidget {
  const factory ExposureSlider({
    required ExposureControl exposure,
    required DuetCameraValue camera,
    Key? key,
  }) = ExposureSlider._;

  const ExposureSlider._({
    required this.exposure,
    required this.camera,
    super.key,
  });

  final ExposureControl exposure;
  final DuetCameraValue camera;

  @override
  Widget build(BuildContext context) {
    final min = camera.activeCamera?.minExposureOffset;
    final max = camera.activeCamera?.maxExposureOffset;
    if (min == null || max == null || min >= max) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder(
      valueListenable: exposure,
      builder: (context, dragged, _) {
        final offset = (dragged ?? camera.exposureOffset).clamp(min, max);
        final sign = offset >= 0 ? '+' : '';
        return Row(
          children: [
            const Icon(Icons.exposure, size: 16, color: Colors.white54),
            Expanded(
              child: Slider(
                value: offset,
                min: min,
                max: max,
                onChanged: (offset) => exposure.value = offset,
                onChangeEnd: exposure.apply,
              ),
            ),
            SizedBox(
              width: 44,
              child: Text(
                '$sign${offset.toStringAsFixed(1)}',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ],
        );
      },
    );
  }
}
