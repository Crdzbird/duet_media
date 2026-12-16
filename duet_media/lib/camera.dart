/// Camera capture: preview, photos, recording, and camera controls.
///
/// The smaller of this package's two halves - import it when you need a
/// camera and nothing else, and the API surface stays to what capture
/// actually involves. On-device detection lives in
/// `package:duet_media/detection.dart`; importing both is the same as
/// importing `package:duet_media/duet_media.dart`.
///
/// ```dart
/// import 'package:duet_media/camera.dart';
///
/// final controller = DuetCameraController();
/// await controller.start();
/// ```
library;

export 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show
        CameraAvailable,
        CameraUnavailable,
        CaptureError,
        CaptureInfo,
        DualCameraMode,
        DuetBackgroundRecording,
        DuetCameraDescription,
        DuetCameraLossReason,
        DuetCameraMode,
        DuetCaptureEvent,
        DuetCompositeConfig,
        DuetCompositeLayout,
        DuetDeviceCapabilities,
        DuetError,
        DuetErrorCode,
        DuetExposureMode,
        DuetFlashMode,
        DuetFocusMode,
        DuetInitialized,
        DuetLensDirection,
        DuetLiveAspectRatio,
        DuetLiveFrameSettings,
        DuetLiveFrameSettingsCopy,
        DuetLiveFrameSize,
        DuetMediaPlatform,
        DuetPaused,
        DuetPhotoCaptureConfig,
        DuetPipPosition,
        DuetPreviewing,
        DuetRecording,
        DuetRecordingEngine,
        DuetRecordingState,
        DuetResolutionConfig,
        DuetResolutionConfigCopy,
        DuetResolutionPreset,
        DuetStabilizationMode,
        DuetStreamConfig,
        DuetStreamConfigCopy,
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
export 'src/duet_camera_lifecycle.dart';
export 'src/duet_camera_recovery.dart';
export 'src/duet_media.dart';
export 'src/extensions/duet_camera_orientation.dart';
export 'src/extensions/duet_recording_state_checks.dart';
export 'src/widgets/duet_camera_preview.dart';
export 'src/widgets/duet_camera_view.dart';
export 'src/widgets/duet_preview_orientation.dart';
