import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';
import 'package:duet_media_example/common/status_line.dart';

/// Suspends the analysis without unloading the model, so it can continue at
/// once. The value is true while it is suspended.
final class AnalysisPause extends SafeNotifier<bool> {
  factory AnalysisPause(DuetCameraController controller, StatusLine status) =
      AnalysisPause._;

  AnalysisPause._(this._controller, this._status) : super(false) {
    _controller.addListener(_onCamera);
  }

  final DuetCameraController _controller;
  final StatusLine _status;

  /// Analysis that was stopped is not suspended when it starts again.
  void _onCamera() {
    if (!_controller.value.isAnalyzing) value = false;
  }

  Future<void> setSuspended({required bool suspended}) {
    final label = suspended ? 'Analysis suspended' : 'Analysis resumed';
    return _status.guard('$label failed', () async {
      await _controller.media.setAnalysisSuspended(suspended: suspended);
      value = suspended;
      _status.value = label;
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onCamera);
    super.dispose();
  }
}
