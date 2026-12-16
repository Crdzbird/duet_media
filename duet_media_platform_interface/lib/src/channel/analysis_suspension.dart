import 'package:duet_media_platform_interface/src/models/models.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show PlatformException;

/// Pauses the frame analysis while nobody can see its results.
///
/// Only an analysis that asks for it with
/// [DuetFrameAnalysisConfig.suspendWhenIdle] is paused, and never one with
/// automatic actions: those have an effect without a listener.
final class AnalysisSuspension {
  /// Creates a switch that pauses and resumes the analysis with [suspend].
  AnalysisSuspension(this.suspend);

  /// Pauses or resumes the analysis of the platform.
  final Future<void> Function({required bool suspended}) suspend;

  /// Whether somebody listens to the results.
  bool Function() hasListener = () => false;

  bool _isEnabled = false;
  bool _isSuspended = false;

  /// Follows the analysis that starts with [config].
  void configure(DuetFrameAnalysisConfig config) {
    _isEnabled = config.suspendWhenIdle && !config.hasAutoActions;
    _isSuspended = false;
  }

  /// Leaves the analysis alone from now on.
  void disable() {
    _isEnabled = false;
    _isSuspended = false;
  }

  /// Pauses or resumes to match the listeners.
  ///
  /// When the platform refuses, the next change of listeners tries again.
  Future<void> update() async {
    if (!_isEnabled) return;
    final isIdle = !hasListener();
    if (isIdle == _isSuspended) return;
    _isSuspended = isIdle;
    try {
      await suspend(suspended: isIdle);
    } on PlatformException catch (e) {
      if (_isSuspended == isIdle) _isSuspended = !isIdle;
      debugPrint(
        'duet_media: setAnalysisSuspended($isIdle) failed: '
        '${e.message ?? e.code}',
      );
    }
  }
}
