import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/camera_targets.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:duet_media_example/recording/recording_option.dart';

/// Records video. The value holds the options of the next recording.
///
/// Whether a recording runs is in the controller's value, which follows the
/// camera itself. A recording that ends on its own, for example because the
/// device is too hot, updates the buttons like one the user stopped.
final class VideoRecording extends SafeNotifier<Set<RecordingOption>> {
  factory VideoRecording(DuetCameraController controller, StatusLine status) =
      VideoRecording._;

  VideoRecording._(this._controller, this._status) : super(const {});

  final DuetCameraController _controller;
  final StatusLine _status;

  void toggleOption(RecordingOption option) => value = value.contains(option)
      ? value.difference({option})
      : value.union({option});

  bool _has(RecordingOption option) => value.contains(option);

  Future<void> start() => _status.guard('Record error', () async {
    final isDual = _controller.value.isDualSession;
    await _controller.startRecording(
      codec: _has(RecordingOption.hevc)
          ? DuetVideoCodec.hevc
          : DuetVideoCodec.h264,
      engine: _has(RecordingOption.mediaCodec)
          ? DuetRecordingEngine.mediaCodec
          : DuetRecordingEngine.mediaRecorder,
      timelapseSpeed: _has(RecordingOption.timelapse) ? 8 : null,
      composite: _has(RecordingOption.composite) && isDual
          ? const DuetCompositeConfig()
          : null,
      background: _has(RecordingOption.background)
          ? const DuetBackgroundRecording(
              notificationTitle: 'DuetMedia is recording',
              notificationText: 'Tap to return to the app',
            )
          : null,
    );
    _status.value = 'Recording...';
  });

  Future<void> pauseOrResume() => _status.guard(
    'Pause/resume error',
    () => _controller.value.isPaused
        ? _controller.resumeRecording()
        : _controller.pauseRecording(),
  );

  /// Stops the recording. The file is finished a moment later and arrives
  /// as an event; `stopRecordingAndAwaitFile` waits for it instead.
  Future<void> stop() => _status.guard('Stop error', () async {
    await _controller.stopRecording();
    _status.value = 'Stopped, waiting for the file';
  });
}
