import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';

/// Records for a fixed time. The value is that time in seconds.
final class TimedRecording extends SafeNotifier<int> {
  factory TimedRecording(DuetCameraController controller, StatusLine status) =
      TimedRecording._;

  TimedRecording._(this._controller, this._status) : super(5);

  final DuetCameraController _controller;
  final StatusLine _status;

  /// `recordFor` starts, waits, stops, and returns the finished file.
  Future<void> record() => _status.guard('Recording error', () async {
    final duration = Duration(seconds: value);
    final video = await _controller.media.recordFor(duration);
    _status.value = 'Recorded ${video.filePath.split('/').last}';
  });
}
