import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/capture/photo_capture.dart';
import 'package:duet_media_example/common/control_button.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the flash mode of the next photo, and changes it when tapped.
final class FlashButton extends StatelessWidget {
  const factory FlashButton({required PhotoCapture photo, Key? key}) =
      FlashButton._;

  const FlashButton._({required this.photo, super.key});

  final PhotoCapture photo;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: photo,
    builder: (context, flash, _) => ControlButton(
      icon: switch (flash) {
        DuetFlashMode.off => Icons.flash_off,
        DuetFlashMode.auto => Icons.flash_auto,
        DuetFlashMode.always => Icons.flash_on,
      },
      label: 'Flash',
      onPressed: photo.nextFlashMode,
    ),
  );
}
