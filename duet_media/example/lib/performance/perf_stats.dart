import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/safe_notifier.dart';

/// The measurements of the analysis, read once per second while shown. The
/// value is null while the overlay is hidden, and empty while no analysis
/// runs.
final class PerfStats extends SafeNotifier<List<DuetCameraPerfStats>?> {
  factory PerfStats(DuetMedia media) = PerfStats._;

  PerfStats._(this._media) : super(null);

  final DuetMedia _media;
  Timer? _timer;

  bool get isShown => value != null;

  void toggle() {
    _timer?.cancel();
    if (isShown) {
      value = null;
      return;
    }
    value = const [];
    const second = Duration(seconds: 1);
    _timer = Timer.periodic(second, (_) => unawaited(_read()));
  }

  /// A failed read keeps the previous numbers; the next one is a second
  /// away.
  Future<void> _read() async {
    try {
      final stats = await _media.getPerfStats();
      if (isShown) value = stats;
    } on Exception catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
