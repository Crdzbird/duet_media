/// On-device detection: frame analysis, power profiles, tracking,
/// detection zones, and the bounding-box overlays.
///
/// Additive to `package:duet_media/camera.dart` rather than a
/// replacement - detection analyses frames from a camera session, so
/// import both (or import `package:duet_media/duet_media.dart`, which is
/// exactly the two combined).
///
/// ```dart
/// import 'package:duet_media/camera.dart';
/// import 'package:duet_media/detection.dart';
///
/// final model = await detectionModelFromAsset('assets/model.tflite');
/// await controller.startFrameAnalysis(
///   DuetFrameAnalysisConfig(modelPath: model),
/// );
/// ```
///
/// What you import is not what you ship. Skipping this library does not
/// shrink the binary - omitting the `duet_media_detection` **package**
/// does, by about 6 MB per ABI on Android and 8 MB on iOS.
///
/// The two are not the same decision, and an app can want one without
/// the other: most of what this library configures - motion, the human
/// heuristic, low-light, the duty cycle - never touches TFLite and runs
/// perfectly in a build without the runtime. Only `modelPath` needs it.
/// Read `queryDeviceCapabilities().supportsObjectDetection` to tell.
library;

export 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show
        DuetAnalysisDutyCycle,
        DuetAnalysisResult,
        DuetCameraPerfStats,
        DuetDetectedObject,
        DuetDetectionActions,
        DuetDetectionActionsCopy,
        DuetDetectionBox,
        DuetDetectionCamera,
        DuetFrameAnalysisConfig,
        DuetFrameAnalysisConfigCopy,
        DuetPowerProfile;

export 'src/extensions/detection_model_from_asset.dart';
export 'src/extensions/duet_analysis_stream.dart';
export 'src/extensions/duet_detection_box_geometry.dart';
export 'src/extensions/duet_tracked_stream.dart';
export 'src/incidents/duet_incident.dart';
export 'src/incidents/duet_incident_recorder.dart';
export 'src/tracking/duet_detection_tracker.dart';
export 'src/tracking/duet_detection_zones.dart';
export 'src/widgets/duet_animated_detection_overlay.dart'
    hide DuetAnimatedDetectionOverlayState;
export 'src/widgets/duet_detection_label_builder.dart';
export 'src/widgets/duet_detection_overlay.dart';
