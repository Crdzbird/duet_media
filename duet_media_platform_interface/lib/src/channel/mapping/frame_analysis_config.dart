import 'package:duet_media_platform_interface/src/channel/mapping/detection_actions.dart';
import 'package:duet_media_platform_interface/src/channel/mapping/stream_config.dart';
import 'package:duet_media_platform_interface/src/generated/duet_media_api.g.dart';
import 'package:duet_media_platform_interface/src/models/models.dart';

/// Writes an analysis configuration for the host.
extension FrameAnalysisConfigToApi on DuetFrameAnalysisConfig {
  /// Maps to the Pigeon config. [DuetFrameAnalysisConfig.allowedObjects]
  /// maps every entry - including [DuetDetectedObject.unknown], whose
  /// classId (-1) matches no real detection - so `{unknown}` becomes
  /// `[-1]` (accept nothing) rather than `[]` (accept everything).
  ApiFrameAnalysisConfig toApi() => ApiFrameAnalysisConfig(
    skipFrames: skipFrames,
    enableHumanDetection: enableHumanDetection,
    motionThreshold: motionThreshold,
    motionDeadZone: motionDeadZone,
    modelPath: modelPath,
    detectionThreshold: detectionThreshold,
    actions: actions.toApi(),
    classActions: perClassActions.entries
        .map(
          (e) => ApiClassActionOverride(
            classId: e.key.classId,
            actions: e.value.toApi(),
          ),
        )
        .toList(),
    debounceMs: debounce.inMilliseconds,
    stream: stream.toApi(),
    camera: camera == null
        ? null
        : ApiDetectionCamera.values.byName(camera!.name),
    allowedClassIds: allowedObjects.map((o) => o.classId).toList(),
    consecutiveHits: consecutiveHits,
    preferredDelegate: preferredDelegate,
    analysisLoadTarget: analysisLoadTarget,
    lowLightThreshold: lowLightThreshold,
    maxDetections: maxDetections,
    analysisThreads: analysisThreads,
    modelOnMotionOnly: modelOnMotionOnly,
    modelKeepAliveMs: modelKeepAlive.inMilliseconds,
    powerProfile: powerProfile?.name,
    analysisDutyOnMs: analysisDutyCycle?.on.inMilliseconds,
    analysisDutyOffMs: analysisDutyCycle?.off.inMilliseconds,
  );
}
