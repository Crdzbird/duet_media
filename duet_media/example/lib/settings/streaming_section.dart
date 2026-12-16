import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/settings/int_slider.dart';
import 'package:duet_media_example/settings/note.dart';
import 'package:duet_media_example/settings/option_switch.dart';
import 'package:duet_media_example/settings/section_title.dart';
import 'package:duet_media_example/settings/stream_camera_choice.dart';
import 'package:duet_media_example/streaming/frame_streaming.dart';
import 'package:duet_media_example/streaming/stream_config_summary.dart';
import 'package:material_ui/material_ui.dart';

/// Every field of [DuetStreamConfig] the manual stream uses.
final class StreamingSection extends StatelessWidget {
  const factory StreamingSection({
    required FrameStreaming streaming,
    required DuetCameraValue camera,
    Key? key,
  }) = StreamingSection._;

  const StreamingSection._({
    required this.streaming,
    required this.camera,
    super.key,
  });

  final FrameStreaming streaming;
  final DuetCameraValue camera;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: streaming,
    builder: (context, config, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('Streaming', details: config.summary),
        StreamCameraChoice(
          camera: camera,
          selected: config.camera,
          onChanged: (target) =>
              streaming.value = config.copyWith(camera: () => target),
        ),
        IntSlider(
          label: 'fps',
          value: config.fps,
          min: 1,
          max: 30,
          onChanged: (fps) => streaming.value = config.copyWith(fps: fps),
        ),
        IntSlider(
          label: 'JPEG quality',
          value: config.jpegQuality,
          min: 10,
          max: 100,
          onChanged: (quality) =>
              streaming.value = config.copyWith(jpegQuality: quality),
        ),
        IntSlider(
          label: 'Max width (px)',
          value: config.maxWidth,
          min: 160,
          max: 1920,
          step: 160,
          onChanged: (width) =>
              streaming.value = config.copyWith(maxWidth: width),
        ),
        OptionSwitch(
          title: 'Auto-stop after 10 s',
          details: 'Off streams until you stop it',
          value: config.duration != null,
          onChanged: (on) => streaming.value = config.copyWith(
            duration: () => on ? const Duration(seconds: 10) : null,
          ),
        ),
        Note(
          camera.isStreaming
              ? 'Streaming now. Changes apply on the next start.'
              : 'Start streaming from the main screen.',
        ),
      ],
    ),
  );
}
