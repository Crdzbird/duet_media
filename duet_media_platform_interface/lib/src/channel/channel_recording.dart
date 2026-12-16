import 'package:duet_media_platform_interface/src/channel/channel_platform.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/background_recording.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/composite_config.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// The recording calls over the platform channel.
mixin ChannelRecording on ChannelPlatform {
  @override
  Future<void> startRecording({
    String? outputDirectory,
    int? videoBitrate,
    Duration? maxDuration,
    bool audioEnabled = true,
    DuetVideoCodec codec = DuetVideoCodec.h264,
    DuetRecordingEngine engine = DuetRecordingEngine.mediaRecorder,
    double? timelapseSpeed,
    DuetCompositeConfig? composite,
    DuetBackgroundRecording? background,
  }) => run(
    () => hostApi.startRecording(
      outputDirectory,
      videoBitrate,
      maxDuration?.inMilliseconds,
      audioEnabled,
      codec.name,
      engine.name,
      timelapseSpeed,
      composite?.toApi(),
      background?.toApi(),
    ),
    onSuccess: const DuetRecording(),
  );

  @override
  Future<void> pauseRecording() =>
      run(hostApi.pauseRecording, onSuccess: const DuetPaused());

  @override
  Future<void> resumeRecording() =>
      run(hostApi.resumeRecording, onSuccess: const DuetRecording());

  @override
  Future<void> stopRecording() =>
      run(hostApi.stopRecording, onSuccess: const DuetPreviewing());
}
