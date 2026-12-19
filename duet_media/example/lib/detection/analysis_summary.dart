import 'package:duet_media/duet_media.dart';

/// A status line for one analyzed frame.
extension AnalysisSummary on DuetAnalysisResult {
  /// The detected object, or a warning about poor light. Null when there is
  /// nothing to report.
  String? get summary {
    final lens = lensDirection;
    final source = lens == null ? '' : ' [${lens.name}]';
    if (objectDetected) {
      return 'Detected: ${objectType.label} (${_percent(objectScore)})$source';
    }
    if (!isLowLight) return null;
    return 'Low light$source: detection unreliable '
        '(${_percent(luminance ?? 0)} brightness)';
  }

  String _percent(double share) => '${(share * 100).toStringAsFixed(0)}%';
}
