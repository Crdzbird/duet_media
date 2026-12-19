import 'package:duet_media_platform_interface/src/models/duet_power_profile.dart';

/// The analysis settings a [DuetPowerProfile] stands for.
///
/// Eco uses the two settings with the largest measured effect: the model only
/// runs on motion, which saves about two thirds of the processor time on a
/// still scene, and the load target is low. Performance limits nothing and
/// makes a device hot, so it suits short sessions.
final class ProfileDefaults {
  const ProfileDefaults._({
    required this.skipFrames,
    this.loadTarget,
    this.threads,
    this.modelOnMotionOnly = false,
  });

  /// The settings of [profile].
  factory ProfileDefaults.of(DuetPowerProfile profile) => switch (profile) {
    DuetPowerProfile.eco => _eco,
    DuetPowerProfile.balanced => _balanced,
    DuetPowerProfile.performance => _performance,
  };

  static const _eco = ProfileDefaults._(
    skipFrames: 2,
    loadTarget: 0.2,
    threads: 1,
    modelOnMotionOnly: true,
  );
  static const _balanced = ProfileDefaults._(skipFrames: 2, loadTarget: 0.5);
  static const _performance = ProfileDefaults._(skipFrames: 1, threads: 4);

  /// Frames between two analyzed ones.
  final int skipFrames;

  /// The part of the time the analysis may be busy, or null without a limit.
  final double? loadTarget;

  /// Threads of one inference, or null for the default of the platform.
  final int? threads;

  /// Whether the model waits for motion.
  final bool modelOnMotionOnly;
}
