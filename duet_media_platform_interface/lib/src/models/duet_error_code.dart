/// Machine-readable error codes emitted by the native implementations.
///
/// These appear as `CaptureError.code` on
/// `DuetMediaPlatform.captureEventStream` and as `DuetError.code` /
/// `PlatformException.code` when a host call fails. Codes are plain
/// strings (not an enum) so a newer native version can introduce codes an
/// older Dart layer simply passes through.
///
/// Casing follows the emitting platform verbatim: shared and
/// Android-originated codes are `lower_snake`, iOS-only configuration
/// failures are `UPPER_SNAKE`.
abstract final class DuetErrorCode {
  // ---------------------------------------------------------------------
  // Camera lifecycle (both platforms unless noted)
  // ---------------------------------------------------------------------

  /// The camera device disconnected mid-session (Android). The session
  /// tears down to the `initialized` state; re-arm with `startPreview`.
  static const cameraDisconnected = 'camera_disconnected';

  /// The camera device reported a fatal error (Android). Like
  /// [cameraDisconnected], the session falls back to `initialized`.
  static const cameraError = 'camera_error';

  /// The capture session was interrupted — phone call, Split View, camera
  /// taken by another app (iOS). Usually followed by automatic resume.
  static const cameraInterrupted = 'camera_interrupted';

  /// `AVCaptureSession` runtime error (iOS); the session attempts
  /// recovery where possible.
  static const cameraRuntimeError = 'camera_runtime_error';

  /// The system shut the session down due to thermal/system pressure
  /// (iOS, dual-camera).
  static const cameraPressureShutdown = 'camera_pressure_shutdown';

  /// No camera is open for the requested operation (Android).
  static const noCamera = 'no_camera';

  /// The requested camera id does not exist on this device (iOS).
  static const cameraNotFound = 'CAMERA_NOT_FOUND';

  /// A capture-session (re)configuration failed (Android). The preview is
  /// rebuilt where possible.
  static const sessionError = 'session_error';

  /// The requested operation is not supported on this OS version
  /// (Android — e.g. pause/resume below API 24).
  static const unsupported = 'unsupported';

  /// A posted camera-thread operation threw unexpectedly (Android).
  static const operationError = 'operation_error';

  /// Background recording was requested but the platform refused the
  /// foreground service (Android) — almost always a missing
  /// `FOREGROUND_SERVICE*` permission in the host app's manifest. The
  /// recording is not started; see the plugin README.
  static const backgroundRecordingUnavailable =
      'background_recording_unavailable';

  /// A recording was finalized because the app went to the background
  /// (iOS). Informational, and emitted alongside the usual
  /// `VideoFileReady`: iOS suspends capture on backgrounding, so the
  /// clip is closed while it is still playable instead of being lost.
  static const recordingFinalizedInBackground =
      'recording_finalized_in_background';

  // ---------------------------------------------------------------------
  // Dual-camera
  // ---------------------------------------------------------------------

  /// The two requested cameras cannot run concurrently on this device
  /// (Android).
  static const dualCameraUnsupported = 'dual_camera_unsupported';

  /// Opening both cameras for a dual session failed (Android).
  static const dualCameraError = 'dual_camera_error';

  /// The dual session exceeded the device's concurrent-stream budget and
  /// was downgraded — photo capture disabled or resolution stepped down
  /// (Android). Informational; the session keeps running.
  static const dualConfigurationDowngraded = 'dual_configuration_downgraded';

  /// The device does not support multi-cam capture (iOS).
  static const multiCamNotSupported = 'MULTI_CAM_NOT_SUPPORTED';

  /// Adding a camera input to the multi-cam session failed (iOS).
  static const cameraInputFailed = 'CAMERA_INPUT_FAILED';

  /// The multi-cam session rejected a camera input (iOS).
  static const cameraInputRejected = 'CAMERA_INPUT_REJECTED';

  /// No video port found for a camera in the multi-cam session (iOS).
  static const cameraPortNotFound = 'CAMERA_PORT_NOT_FOUND';

  /// The multi-cam session rejected a video data output (iOS).
  static const videoOutputRejected = 'VIDEO_OUTPUT_REJECTED';

  /// The multi-cam session rejected a video connection (iOS).
  static const videoConnectionRejected = 'VIDEO_CONNECTION_REJECTED';

  /// The multi-cam session rejected a photo output (iOS).
  static const photoOutputRejected = 'PHOTO_OUTPUT_REJECTED';

  /// The multi-cam session rejected a photo connection (iOS).
  static const photoConnectionRejected = 'PHOTO_CONNECTION_REJECTED';

  /// Selecting a multi-cam-compatible camera format failed (iOS).
  static const formatConfigFailed = 'FORMAT_CONFIG_FAILED';

  // ---------------------------------------------------------------------
  // Recording
  // ---------------------------------------------------------------------

  /// Starting or running a recording failed (Android `MediaRecorder`
  /// errors, failed recorder start).
  static const recordingError = 'recording_error';

  /// An in-flight recording failed and was finalized early (iOS asset
  /// writer error).
  static const recordingFailed = 'recording_failed';

  /// Recording could not start — output setup failed (iOS).
  static const recordingStartFailed = 'RECORDING_START_FAILED';

  /// Informational `MediaRecorder` notice that is not a failure
  /// (Android — e.g. approaching limits).
  static const recordingInfo = 'recording_info';

  // ---------------------------------------------------------------------
  // Photo capture
  // ---------------------------------------------------------------------

  /// A still capture failed (iOS). On Android the equivalent failure —
  /// including the 5-second capture watchdog timeout — rejects the
  /// `takePicture` future instead of emitting an event.
  static const photoCaptureFailed = 'PHOTO_CAPTURE_FAILED';

  /// A scheduled auto-capture shot failed (Android).
  static const autoCaptureError = 'auto_capture_error';

  // ---------------------------------------------------------------------
  // Analysis & streaming
  // ---------------------------------------------------------------------

  /// The TFLite model at `DuetFrameAnalysisConfig.modelPath` failed to
  /// load (both platforms). Analysis continues motion-only.
  static const modelLoadFailed = 'model_load_failed';

  /// The camera requested by `DuetFrameAnalysisConfig.camera` is not part of
  /// the active session, so nothing is analyzed (all platforms).
  static const analysisCameraUnavailable = 'analysis_camera_unavailable';

  /// The camera requested by `DuetStreamConfig.camera` is not part of the
  /// active session (both platforms).
  static const streamCameraUnavailable = 'stream_camera_unavailable';

  // ---------------------------------------------------------------------
  // Host-call failures (PlatformException.code / DuetError.code)
  // ---------------------------------------------------------------------

  /// Camera and/or microphone permission was denied (both platforms).
  static const permissionDenied = 'permission_denied';

  /// `initialize` was called before the session exists (iOS).
  static const notInitialized = 'NOT_INITIALIZED';

  /// Session initialization failed (Android).
  static const initError = 'init_error';

  /// The plugin is not attached to a Flutter engine (Android).
  static const noEngine = 'no_engine';

  // ---------------------------------------------------------------------
  // Dart-side
  // ---------------------------------------------------------------------

  /// A native event arrived missing required fields (e.g. a
  /// `videoFileReady` without a file path). Emitted by the Dart layer
  /// instead of throwing inside the platform-channel handler.
  static const malformedEvent = 'malformed_event';
}
