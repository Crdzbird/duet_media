import 'dart:io';

/// The processor time this app has used, in seconds, or null where the
/// system does not tell (only Android and Linux do).
///
/// Divided by the elapsed time it gives the number of busy cores. That is
/// the closest thing to a power reading without extra tools, and it follows
/// how hot the device gets.
///
/// `/proc/self/stat` lists the times in hundredths of a second, after the
/// process name. The name can contain spaces and ends with a parenthesis,
/// so the fields are counted from there.
double? cpuSeconds() {
  try {
    final fields = File('/proc/self/stat').readAsStringSync().split(' ');
    final nameEnd = fields.indexWhere((field) => field.endsWith(')'));
    final times = fields.sublist(nameEnd + 1);
    final user = int.parse(times[11]);
    final system = int.parse(times[12]);
    return (user + system) / 100.0;
  } on Exception {
    return null;
  }
}
