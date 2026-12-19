import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';

/// The newest streamed frame of each camera, by camera id.
///
/// Frames arrive here from the manual stream and from a stream started by a
/// detection. In a dual session both cameras can stream at once.
final class StreamFrames extends SafeNotifier<Map<String, DuetStreamFrame>> {
  factory StreamFrames(DuetCameraController controller) = StreamFrames._;

  StreamFrames._(this._controller) : super(const {}) {
    _source = _currentSource;
    _frames = _controller.media.streamFrameStream.listen(_onFrame);
    _controller.addListener(_onCamera);
  }

  final DuetCameraController _controller;
  late final StreamSubscription<DuetStreamFrame> _frames;
  late Object _source;
  int _count = 0;

  /// How many frames arrived since the frames were last cleared.
  int get count => _count;

  /// What the frames come from. When it changes, the old frames are stale.
  Object get _currentSource {
    final camera = _controller.value;
    return (
      camera.activeCameraId,
      camera.isPreviewing,
      camera.isAnalyzing,
      camera.isStreaming,
    );
  }

  void _onCamera() {
    if (_currentSource == _source) return;
    _source = _currentSource;
    _count = 0;
    value = const {};
  }

  void _onFrame(DuetStreamFrame frame) {
    if (!_controller.value.isPreviewing) return;
    _count++;
    value = {...value, frame.cameraId ?? '': frame};
  }

  @override
  void dispose() {
    _controller.removeListener(_onCamera);
    unawaited(_frames.cancel());
    super.dispose();
  }
}
