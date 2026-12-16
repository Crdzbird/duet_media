import 'package:equatable/equatable.dart';

/// Runs frame analysis in bursts instead of continuously.
///
/// Power scales with the duty ratio: analysing 2 s in every 10 does
/// roughly a fifth of the work. Unlike a cadence target, which spreads
/// the same coverage more thinly, this trades whole spans of blindness
/// for idle time - the honest shape for battery-first monitoring, where
/// a check every few seconds is enough and continuous attention is not.
///
/// The camera keeps running; only analysis pauses, so nothing has to be
/// re-initialized and a burst starts immediately when the window opens.
final class DuetAnalysisDutyCycle extends Equatable {
  /// Creates a duty cycle of [on] analysing and [off] idle.
  const DuetAnalysisDutyCycle({required this.on, required this.off});

  /// How long each analysing burst lasts.
  final Duration on;

  /// How long analysis idles between bursts. [Duration.zero] analyses
  /// continuously.
  final Duration off;

  /// Fraction of wall time spent analysing (1.0 when [off] is zero).
  double get ratio {
    final total = on.inMilliseconds + off.inMilliseconds;
    if (total <= 0) return 1;
    return on.inMilliseconds / total;
  }

  @override
  List<Object?> get props => [on, off];
}
