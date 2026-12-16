import 'package:duet_media_platform_interface/src/models/duet_analysis_duty_cycle.dart';
import 'package:duet_media_platform_interface/src/models/duet_detected_object.dart';
import 'package:duet_media_platform_interface/src/models/duet_detection_actions.dart';
import 'package:duet_media_platform_interface/src/models/duet_detection_camera.dart';
import 'package:duet_media_platform_interface/src/models/duet_power_profile.dart';
import 'package:duet_media_platform_interface/src/models/duet_stream_config.dart';
import 'package:equatable/equatable.dart';

/// Configuration for native-side frame analysis
/// (`DuetMediaPlatform.startFrameAnalysis`).
///
/// The defaults defined here are the single source of truth — passing
/// `const DuetFrameAnalysisConfig()` runs motion-only analysis on the back
/// camera at ~10fps with no auto-triggered actions.
final class DuetFrameAnalysisConfig extends Equatable {
  /// Creates a [DuetFrameAnalysisConfig].
  const DuetFrameAnalysisConfig({
    this.skipFrames = 3,
    this.enableHumanDetection = false,
    this.motionThreshold = 0.05,
    this.motionDeadZone = 15,
    this.modelPath,
    this.detectionThreshold = 0.5,
    this.actions = const DuetDetectionActions(),
    this.perClassActions = const {},
    this.debounce = const Duration(seconds: 3),
    this.stream = const DuetStreamConfig(),
    this.camera,
    this.allowedObjects = const {},
    this.consecutiveHits = 1,
    this.lowLightThreshold = 0.15,
    this.preferredDelegate,
    this.analysisLoadTarget,
    this.maxDetections = 16,
    this.analysisThreads,
    this.modelOnMotionOnly = false,
    this.modelKeepAlive = const Duration(seconds: 5),
    this.powerProfile,
    this.analysisDutyCycle,
    this.suspendWhenIdle = false,
  }) : assert(skipFrames >= 0, 'skipFrames must not be negative'),
       assert(
         motionThreshold >= 0 && motionThreshold <= 1,
         'motionThreshold must be 0.0 to 1.0',
       ),
       assert(
         motionDeadZone >= 0 && motionDeadZone <= 255,
         'motionDeadZone must be 0 to 255',
       ),
       assert(
         detectionThreshold >= 0 && detectionThreshold <= 1,
         'detectionThreshold must be 0.0 to 1.0',
       ),
       assert(consecutiveHits >= 1, 'consecutiveHits must be at least 1'),
       assert(
         lowLightThreshold >= 0 && lowLightThreshold <= 1,
         'lowLightThreshold must be 0.0 to 1.0',
       ),
       assert(maxDetections >= 1, 'maxDetections must be at least 1'),
       assert(
         analysisLoadTarget == null ||
             (analysisLoadTarget >= 0.05 && analysisLoadTarget <= 0.9),
         'analysisLoadTarget must be 0.05 to 0.9',
       ),
       assert(
         analysisThreads == null ||
             (analysisThreads >= 1 && analysisThreads <= 8),
         'analysisThreads must be 1 to 8',
       );

  /// Builds a configuration from a [DuetPowerProfile], which picks the
  /// power-related knobs — cadence target, motion gating, thread cap and
  /// how eagerly the thermal ladder engages — so callers do not have to
  /// discover the good combinations themselves.
  ///
  /// Everything else is passed straight through, and any of the derived
  /// knobs can be overridden by naming it explicitly:
  ///
  /// ```dart
  /// // Eco, but react faster to a subject that never moves.
  /// DuetFrameAnalysisConfig.forProfile(
  ///   DuetPowerProfile.eco,
  ///   modelPath: model,
  ///   modelKeepAlive: const Duration(seconds: 2),
  /// );
  /// ```
  factory DuetFrameAnalysisConfig.forProfile(
    DuetPowerProfile profile, {
    String? modelPath,
    DuetDetectionCamera? camera,
    bool enableHumanDetection = false,
    double detectionThreshold = 0.5,
    DuetDetectionActions actions = const DuetDetectionActions(),
    Map<DuetDetectedObject, DuetDetectionActions> perClassActions = const {},
    Set<DuetDetectedObject> allowedObjects = const {},
    int consecutiveHits = 1,
    Duration debounce = const Duration(seconds: 3),
    DuetStreamConfig stream = const DuetStreamConfig(),
    int maxDetections = 16,
    int? skipFrames,
    double? analysisLoadTarget,
    bool? modelOnMotionOnly,
    int? analysisThreads,
    Duration? modelKeepAlive,
    DuetAnalysisDutyCycle? analysisDutyCycle,
    bool suspendWhenIdle = false,
    double? motionThreshold,
  }) {
    // Eco leans on the two effects that measured largest: motion gating
    // (~68% of analysis CPU on a static scene) and a low load target.
    // Performance deliberately caps nothing — it is the configuration
    // that gets devices hot, offered honestly for short sessions.
    final (
      int defaultSkip,
      double? defaultTarget,
      bool defaultGate,
      int? defaultThreads,
    ) = switch (profile) {
      DuetPowerProfile.eco => (2, 0.2, true, 2),
      DuetPowerProfile.balanced => (2, 0.5, false, null),
      DuetPowerProfile.performance => (1, null, false, null),
    };
    return DuetFrameAnalysisConfig(
      modelPath: modelPath,
      camera: camera,
      enableHumanDetection: enableHumanDetection,
      detectionThreshold: detectionThreshold,
      actions: actions,
      perClassActions: perClassActions,
      allowedObjects: allowedObjects,
      consecutiveHits: consecutiveHits,
      debounce: debounce,
      stream: stream,
      maxDetections: maxDetections,
      skipFrames: skipFrames ?? defaultSkip,
      analysisLoadTarget: analysisLoadTarget ?? defaultTarget,
      modelOnMotionOnly: modelOnMotionOnly ?? defaultGate,
      analysisThreads: analysisThreads ?? defaultThreads,
      modelKeepAlive: modelKeepAlive ?? const Duration(seconds: 5),
      powerProfile: profile,
      analysisDutyCycle: analysisDutyCycle,
      suspendWhenIdle: suspendWhenIdle,
      motionThreshold: motionThreshold ?? 0.05,
    );
  }

  /// Process every Nth frame (default 3 = ~10fps at 30fps capture).
  final int skipFrames;

  /// Whether to run human shape detection (heavier, ~5-15ms per frame).
  final bool enableHumanDetection;

  /// Fraction of the frame that must change for motion to be reported,
  /// 0.0 to 1.0 (default 0.05).
  ///
  /// Each analyzed frame is reduced to a 160x120 luma grid and compared
  /// with the previous analyzed frame. A grid cell counts as changed when
  /// its luma moved by more than [motionDeadZone] steps (0-255).
  /// `DuetAnalysisResult.changePercentage` is the changed fraction, and
  /// `DuetAnalysisResult.motionDetected` is true when it is strictly
  /// greater than this threshold. So 0.0 reports any changed cell but never
  /// a still frame, 1.0 never reports motion, and lower values are more
  /// sensitive. The first frame after a start or reset has nothing to
  /// compare with and never reports motion.
  ///
  /// The same flag gates [enableHumanDetection] and [modelOnMotionOnly].
  /// Values outside 0.0-1.0 fail an assertion in debug builds; the native
  /// detector clamps them to that range, and treats NaN as 0.05. The rule
  /// is the same on Android, iOS and macOS, which share the detector.
  final double motionThreshold;

  /// Luma change (0-255) a grid cell must exceed to count as changed, so
  /// sensor noise is ignored (default 15). See [motionThreshold].
  final int motionDeadZone;

  /// Absolute path to a TFLite object-detection model. When set, native
  /// runs the model on analyzed frames (in addition to motion). Null
  /// disables object detection.
  final String? modelPath;

  /// Minimum detection score (0.0–1.0) to report/act on.
  final double detectionThreshold;

  /// Actions to auto-trigger when an object is detected. The default
  /// triggers nothing (analysis results still stream to Dart). Categories
  /// listed in [perClassActions] use their override instead of this set.
  final DuetDetectionActions actions;

  /// Per-category action overrides: when the winning detection's category
  /// has an entry here, that entry replaces [actions] for the event —
  /// e.g. `{person: DuetDetectionActions(startRecording: true),
  /// dog: DuetDetectionActions(takePhoto: true)}`. Categories without an
  /// entry fall back to [actions]; an entry that enables nothing silences
  /// its category. The [debounce] window stays global across categories.
  /// [DuetDetectedObject.unknown] never matches a real detection, so an
  /// entry for it is inert. Empty (the default) applies [actions] to
  /// every category.
  final Map<DuetDetectedObject, DuetDetectionActions> perClassActions;

  /// Minimum interval between auto-triggered action events.
  final Duration debounce;

  /// Streaming parameters used when [actions] enables `startStreaming`.
  ///
  /// A null [DuetStreamConfig.duration] (the default) makes the native
  /// side apply its own 10-second post-detection window for
  /// detection-triggered streams.
  final DuetStreamConfig stream;

  /// Camera streams to analyze.
  ///
  /// Null, the default, is the active camera of a single camera session,
  /// whichever way it faces, and the back camera in dual mode.
  /// A camera the session does not run is reported as
  /// `DuetErrorCode.analysisCameraUnavailable`.
  final DuetDetectionCamera? camera;

  /// Object categories to report/act on — the highest-scoring detection
  /// of an allowed category wins, others are ignored. Empty accepts every
  /// category. [DuetDetectedObject.unknown] never matches a real
  /// detection, so `{DuetDetectedObject.unknown}` accepts nothing.
  final Set<DuetDetectedObject> allowedObjects;

  /// Number of consecutive analyzed frames the same class must appear in
  /// before it is reported or triggers [actions]. Raising this suppresses
  /// single-frame misclassifications.
  final int consecutiveHits;

  /// Average-luminance threshold (0.0–1.0) below which a frame is
  /// reported as low-light. Detection models are unreliable in the dark;
  /// callers can surface a warning or switch behavior.
  final double lowLightThreshold;

  /// Detector acceleration preference: null and 'xnnpack' try XNNPACK and
  /// fall back to the CPU when it rejects the model; 'cpu' skips XNNPACK.
  /// 'nnapi' is no longer available and behaves like null. The one in use
  /// is reported by `DuetCameraPerfStats.activeDelegate`.
  final String? preferredDelegate;

  /// Adaptive analysis cadence (roadmap P2.4). When set (valid range
  /// 0.05-0.9), [skipFrames] becomes the FLOOR and the analyzer
  /// auto-tunes the effective skip so the analysis worker's busy
  /// fraction stays near this target — 0.5 keeps analysis to roughly
  /// half of wall time regardless of model speed or thermal throttling.
  /// The live value is observable via
  /// `DuetCameraPerfStats.effectiveSkipFrames`. Null keeps the fixed
  /// [skipFrames] cadence.
  final double? analysisLoadTarget;

  /// Maximum detections reported per analyzed frame (bounding boxes and
  /// the winner scan). Clamped to 1-64 by the platforms; the model's own
  /// post-process cap (often 25) still applies underneath. Raise it for
  /// crowded scenes, lower it to trim per-frame result payloads.
  final int maxDetections;

  /// Caps the inference thread pool (1-8); null uses the platform's auto
  /// policy — `min(4, cores/2)`, floor 2 (so 4 on most modern phones).
  ///
  /// **This is the strongest single lever against device heat.**
  /// Inference dominates the analysis budget, and on big.LITTLE phones
  /// every extra thread parks another big core at high clock. Dual mode
  /// runs two pools at once, so a 4-thread default becomes 8 threads.
  /// Lowering it trades inference latency for sustained thermal
  /// headroom; pair it with [analysisLoadTarget] so the cadence adapts to
  /// the slower inference instead of dropping frames.
  final int? analysisThreads;

  /// Runs the object-detection model only on frames where motion was
  /// detected (default false = infer on every analyzed frame).
  ///
  /// Motion detection costs well under a millisecond; inference costs
  /// tens of milliseconds, so a camera watching a still scene — a
  /// tripod, a doorbell, a phone on a desk — otherwise pays full
  /// inference to find nothing. This is the single largest power saving
  /// available for monitoring workloads.
  ///
  /// While the scene is static the previous frame's detections are
  /// replayed rather than cleared: nothing moved, so they remain the
  /// best estimate, and overlays and the detection tracker stay steady
  /// instead of flickering objects out and back in. Detection ACTIONS
  /// (auto photo/record/stream) fire only on frames that actually ran
  /// inference, so a frozen scene cannot re-trigger them.
  ///
  /// [modelKeepAlive] bounds how stale that replay can get.
  final bool modelOnMotionOnly;

  /// Longest gap between forced inferences while [modelOnMotionOnly] is
  /// on (default 5 s); ignored otherwise.
  ///
  /// Motion detection can miss a subject that arrives slowly or settles
  /// below the threshold, so inference runs at least this often
  /// regardless. Shorter is safer and costs more.
  final Duration modelKeepAlive;

  /// The profile this configuration came from, when built with
  /// [DuetFrameAnalysisConfig.forProfile].
  ///
  /// Reaches the platform because [DuetPowerProfile.eco] also biases the
  /// thermal ladder one rung earlier — shedding analysis cadence and
  /// stream fps before the device is hot instead of after. The remaining
  /// knobs a profile implies are already resolved into the fields above.
  final DuetPowerProfile? powerProfile;

  /// Runs analysis in bursts rather than continuously (roadmap P5.4).
  ///
  /// Null analyses every eligible frame. Power scales with
  /// [DuetAnalysisDutyCycle.ratio], and the blind spans are real — use
  /// it where a periodic check is genuinely enough.
  final DuetAnalysisDutyCycle? analysisDutyCycle;

  /// Suspends analysis while nothing can observe it (roadmap P5.5):
  /// no listener on `analysisStream` and no auto-actions configured.
  ///
  /// Off by default, because "nothing is listening" is a judgement about
  /// the app's intent, not the plugin's. Turn it on when a screen may
  /// navigate away without calling `stopFrameAnalysis` — the model stays
  /// loaded, so resuming on the next subscribe is immediate rather than
  /// paying a re-load.
  final bool suspendWhenIdle;

  /// Whether the active configuration triggers platform-side actions,
  /// which must keep running whether or not Dart is listening.
  bool get hasAutoActions =>
      actions.takePhoto ||
      actions.startRecording ||
      actions.startStreaming ||
      perClassActions.values.any(
        (a) => a.takePhoto || a.startRecording || a.startStreaming,
      );

  @override
  List<Object?> get props => [
    skipFrames,
    enableHumanDetection,
    motionThreshold,
    motionDeadZone,
    modelPath,
    detectionThreshold,
    actions,
    perClassActions,
    debounce,
    stream,
    camera,
    allowedObjects,
    consecutiveHits,
    lowLightThreshold,
    preferredDelegate,
    analysisLoadTarget,
    maxDetections,
    analysisThreads,
    modelOnMotionOnly,
    modelKeepAlive,
    powerProfile,
    analysisDutyCycle,
    suspendWhenIdle,
  ];
}
