import 'package:duet_media/src/media/media_analysis.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Streams camera frames as JPEG.
abstract class MediaStreaming extends MediaAnalysis {
  /// Starts streaming JPEG frames to [streamFrameStream], independent of
  /// detection.
  ///
  /// With the default config ([DuetStreamConfig.duration] null) the
  /// stream runs until [stopStreaming]; set a duration to auto-stop
  /// after that long. (Detection-triggered streams configured via
  /// `startFrameAnalysis` treat a null duration as the native 10-second
  /// post-detection window instead.)
  ///
  /// [DuetStreamConfig.live] sets the size, aspect ratio and quality of
  /// the frames; read `DuetStreamFrame.width` and `height` for what was
  /// delivered. Calling this again while streaming replaces the config,
  /// which is how a running stream changes size:
  ///
  /// ```dart
  /// await media.startStreaming(
  ///   const DuetStreamConfig(
  ///     fps: 10,
  ///     live: DuetLiveFrameSettings(
  ///       size: DuetLiveFrameSize.bounds(width: 1280, height: 720),
  ///       aspectRatio: DuetLiveAspectRatio.sixteenByNine,
  ///     ),
  ///   ),
  /// );
  /// ```
  Future<void> startStreaming([
    DuetStreamConfig config = const DuetStreamConfig(),
  ]) => platform.startStreaming(config);

  /// Stops frame streaming (manual or detection-triggered).
  Future<void> stopStreaming() => platform.stopStreaming();

  /// Stream of JPEG camera frames emitted while streaming is active -
  /// ready for `Image.memory` display or upload to a backend.
  Stream<DuetStreamFrame> get streamFrameStream => platform.streamFrameStream;
}
