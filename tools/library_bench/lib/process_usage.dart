import 'dart:io';

/// The processor time and the memory of this app.
abstract final class ProcessUsage {
  static const _ticksPerSecond = 100;

  /// How much of one processor core the app uses during [duration], in percent.
  static Future<int> cpuPercent(Duration duration) async {
    final before = _ticks();
    await Future<void>.delayed(duration);
    final seconds = (_ticks() - before) / _ticksPerSecond;
    return (seconds * 1e6 * 100 / duration.inMicroseconds).round();
  }

  /// The memory in use, in MB.
  static int memoryMb() => ProcessInfo.currentRss ~/ (1024 * 1024);

  static int _ticks() {
    final stat = File('/proc/self/stat').readAsStringSync();
    final fields = stat.substring(stat.lastIndexOf(')') + 2).split(' ');
    return int.parse(fields[11]) + int.parse(fields[12]);
  }
}
