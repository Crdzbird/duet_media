import 'package:duet_media/duet_media.dart';

/// The analysis configurations to compare, by the name in the report. All
/// look at the same scene, in this order.
///
/// - `model_skip1`: every frame, no limits. The others compare with it.
/// - `model_gated_static`: the model runs only on motion. Point the camera
///   at something still, or this shows no difference.
/// - `model_profile_*`: the ready-made power profiles.
/// - `model_skip1_*`: one fixed delegate instead of the automatic choice;
///   `dg` and `analyze` in the report tell which is faster.
/// - `model_threads_*`: fewer threads mean less heat (`cpu_cores`) and
///   slower results (`analyze`).
/// - `model_adaptive_t30`: keeps the worker 30% busy; `skip` rises above 1.
Map<String, DuetFrameAnalysisConfig> modelConfigs(String model) {
  final base = DuetFrameAnalysisConfig(modelPath: model, skipFrames: 1);
  return {
    'model_skip1': base,
    'model_gated_static': base.copyWith(modelOnMotionOnly: true),
    for (final profile in [DuetPowerProfile.eco, DuetPowerProfile.balanced])
      'model_profile_${profile.name}': DuetFrameAnalysisConfig.forProfile(
        profile,
        modelPath: model,
      ),
    for (final delegate in ['xnnpack', 'cpu'])
      'model_skip1_$delegate': base.copyWith(preferredDelegate: () => delegate),
    'model_threads_auto': base,
    for (final threads in [4, 3, 2, 1])
      'model_threads_$threads': base.copyWith(analysisThreads: () => threads),
    'model_adaptive_t30': base.copyWith(analysisLoadTarget: () => 0.3),
  };
}
