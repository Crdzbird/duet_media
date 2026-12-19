import 'package:duet_media/duet_media.dart';

/// Describes a [DuetStreamConfig] in one line.
extension StreamConfigSummary on DuetStreamConfig {
  /// For example `both, 5fps, q70, 640px, until stopped`.
  String get summary {
    final window = duration;
    final end = window == null ? 'until stopped' : '${window.inSeconds}s';
    final target = camera?.name ?? 'active camera';
    return '$target, ${fps}fps, q$jpegQuality, ${maxWidth}px, $end';
  }
}
