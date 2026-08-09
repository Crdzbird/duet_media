/// Dual-camera video capture with single and dual-camera modes.
library;

export 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show
        CaptureError,
        CaptureInfo,
        DualCameraMode,
        DuetAnalysisDutyCycle,
        DuetAnalysisResult,
        DuetBackgroundRecording,
        DuetCameraDescription,
        DuetCameraMode,
        DuetCameraPerfStats,
        DuetCaptureEvent,
        DuetCompositeConfig,
        DuetCompositeLayout,
        DuetDetectedObject,
        DuetDetectionActions,
        DuetDetectionBox,
        DuetDetectionCamera,
        DuetDeviceCapabilities,
        DuetError,
        DuetErrorCode,
        DuetExposureMode,
        DuetFlashMode,
        DuetFocusMode,
        DuetFrameAnalysisConfig,
        DuetInitialized,
        DuetLensDirection,
        DuetMediaPlatform,
        DuetPaused,
        DuetPhotoCaptureConfig,
        DuetPipPosition,
        DuetPowerProfile,
        DuetPreviewing,
        DuetRecording,
        DuetRecordingEngine,
        DuetRecordingState,
        DuetResolutionConfig,
        DuetResolutionPreset,
        DuetStabilizationMode,
        DuetStreamConfig,
        DuetStreamFrame,
        DuetTextureIds,
        DuetUninitialized,
        DuetVideoCodec,
        FrameIntervalPhotoCapture,
        PhotoCaptured,
        SingleCameraMode,
        StateChanged,
        TimedPhotoCapture,
        VideoFileReady;

export 'src/duet_camera_controller.dart';
export 'src/duet_camera_recovery.dart';
export 'src/duet_media.dart';
export 'src/tracking/duet_detection_tracker.dart';
export 'src/tracking/duet_detection_zones.dart';
export 'src/widgets/duet_animated_detection_overlay.dart'
    hide DuetAnimatedDetectionOverlayState;
export 'src/widgets/duet_camera_preview.dart';
export 'src/widgets/duet_detection_overlay.dart';
