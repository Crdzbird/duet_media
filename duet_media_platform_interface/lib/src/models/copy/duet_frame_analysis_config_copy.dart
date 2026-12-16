import 'package:duet_media_platform_interface/src/models/duet_analysis_duty_cycle.dart';
import 'package:duet_media_platform_interface/src/models/duet_detected_object.dart';
import 'package:duet_media_platform_interface/src/models/duet_detection_actions.dart';
import 'package:duet_media_platform_interface/src/models/duet_detection_camera.dart';
import 'package:duet_media_platform_interface/src/models/duet_frame_analysis_config.dart';
import 'package:duet_media_platform_interface/src/models/duet_power_profile.dart';
import 'package:duet_media_platform_interface/src/models/duet_stream_config.dart';

/// Copy support for [DuetFrameAnalysisConfig].
extension DuetFrameAnalysisConfigCopy on DuetFrameAnalysisConfig {
  /// Copies with the given fields replaced. The nullable fields take a
  /// getter: pass `modelPath: () => null` to clear one, omit it to keep it.
  DuetFrameAnalysisConfig copyWith({
    int? skipFrames,
    bool? enableHumanDetection,
    double? motionThreshold,
    int? motionDeadZone,
    String? Function()? modelPath,
    double? detectionThreshold,
    DuetDetectionActions? actions,
    Map<DuetDetectedObject, DuetDetectionActions>? perClassActions,
    Duration? debounce,
    DuetStreamConfig? stream,
    DuetDetectionCamera? Function()? camera,
    Set<DuetDetectedObject>? allowedObjects,
    int? consecutiveHits,
    double? lowLightThreshold,
    String? Function()? preferredDelegate,
    double? Function()? analysisLoadTarget,
    int? maxDetections,
    int? Function()? analysisThreads,
    bool? modelOnMotionOnly,
    Duration? modelKeepAlive,
    DuetPowerProfile? Function()? powerProfile,
    DuetAnalysisDutyCycle? Function()? analysisDutyCycle,
    bool? suspendWhenIdle,
  }) => DuetFrameAnalysisConfig(
    skipFrames: skipFrames ?? this.skipFrames,
    enableHumanDetection: enableHumanDetection ?? this.enableHumanDetection,
    motionThreshold: motionThreshold ?? this.motionThreshold,
    motionDeadZone: motionDeadZone ?? this.motionDeadZone,
    modelPath: modelPath == null ? this.modelPath : modelPath(),
    detectionThreshold: detectionThreshold ?? this.detectionThreshold,
    actions: actions ?? this.actions,
    perClassActions: perClassActions ?? this.perClassActions,
    debounce: debounce ?? this.debounce,
    stream: stream ?? this.stream,
    camera: camera == null ? this.camera : camera(),
    allowedObjects: allowedObjects ?? this.allowedObjects,
    consecutiveHits: consecutiveHits ?? this.consecutiveHits,
    lowLightThreshold: lowLightThreshold ?? this.lowLightThreshold,
    preferredDelegate: preferredDelegate == null
        ? this.preferredDelegate
        : preferredDelegate(),
    analysisLoadTarget: analysisLoadTarget == null
        ? this.analysisLoadTarget
        : analysisLoadTarget(),
    maxDetections: maxDetections ?? this.maxDetections,
    analysisThreads: analysisThreads == null
        ? this.analysisThreads
        : analysisThreads(),
    modelOnMotionOnly: modelOnMotionOnly ?? this.modelOnMotionOnly,
    modelKeepAlive: modelKeepAlive ?? this.modelKeepAlive,
    powerProfile: powerProfile == null ? this.powerProfile : powerProfile(),
    analysisDutyCycle: analysisDutyCycle == null
        ? this.analysisDutyCycle
        : analysisDutyCycle(),
    suspendWhenIdle: suspendWhenIdle ?? this.suspendWhenIdle,
  );
}
