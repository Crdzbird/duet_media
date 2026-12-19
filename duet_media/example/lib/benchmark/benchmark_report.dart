import 'package:flutter/foundation.dart';

/// Collects the result lines and prints them together at the end, so the
/// rest of the log does not split them.
final class BenchmarkReport {
  factory BenchmarkReport() = BenchmarkReport._;

  BenchmarkReport._();

  final _lines = StringBuffer();

  void add(String line) => _lines.writeln(line);

  /// The markers and the `DUET_BENCH|` prefix are what tools search for.
  void printToLog() {
    debugPrint('==DUET_BENCH_START==');
    for (final line in _lines.toString().split('\n')) {
      debugPrint('DUET_BENCH| $line');
    }
    debugPrint('==DUET_BENCH_END==');
  }
}
