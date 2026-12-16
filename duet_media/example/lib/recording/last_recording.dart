import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';

/// The newest finished recording, or null.
///
/// Files arrive on `videoFileStream` however the recording was started: by
/// the button, by a detection or by `recordFor`.
final class LastRecording extends SafeNotifier<VideoFileReady?> {
  factory LastRecording(DuetCameraController controller, StatusLine status) =
      LastRecording._;

  LastRecording._(this._controller, this._status) : super(null) {
    _files = _controller.media.videoFileStream.listen(_onFile);
  }

  final DuetCameraController _controller;
  final StatusLine _status;
  late final StreamSubscription<VideoFileReady> _files;

  /// The controller is not initialized while the benchmark records, so its
  /// files are skipped, as are files without a picture to show.
  void _onFile(VideoFileReady file) {
    if (!_controller.value.isInitialized || file.thumbnailPath == null) return;
    value = file;
  }

  Future<void> saveToGallery() => _status.guard('Gallery save error', () async {
    final file = value;
    if (file == null) return;
    final id = await _controller.saveToGallery(file.filePath);
    _status.value = 'Saved to gallery: $id';
  });

  void clear() => value = null;

  @override
  void dispose() {
    unawaited(_files.cancel());
    super.dispose();
  }
}
