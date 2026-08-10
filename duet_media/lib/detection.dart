/// On-device detection: frame analysis, power profiles, tracking,
/// detection zones, and the bounding-box overlays.
///
/// Additive to `package:duet_media/camera.dart` rather than a
/// replacement — detection analyses frames from a camera session, so
/// import both (or import `package:duet_media/duet_media.dart`, which is
/// exactly the two combined).
///
/// ```dart
/// import 'package:duet_media/camera.dart';
/// import 'package:duet_media/detection.dart';
///
/// await controller.media.startFrameAnalysis(
///   DuetFrameAnalysisConfig.forProfile(DuetPowerProfile.eco, modelPath: m),
/// );
/// ```
///
/// Note this changes what you IMPORT, not what you ship: the TFLite
/// runtime is compiled into the platform packages either way, so
/// skipping this library does not shrink the binary.
library;

export 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show
        DuetAnalysisDutyCycle,
        DuetAnalysisResult,
        DuetCameraPerfStats,
        DuetDetectedObject,
        DuetDetectionActions,
        DuetDetectionBox,
        DuetDetectionCamera,
        DuetFrameAnalysisConfig,
        DuetPowerProfile;

export 'src/tracking/duet_detection_tracker.dart';
export 'src/tracking/duet_detection_zones.dart';
export 'src/widgets/duet_animated_detection_overlay.dart'
    hide DuetAnimatedDetectionOverlayState;
export 'src/widgets/duet_detection_overlay.dart';
