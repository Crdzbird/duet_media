import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/generated/duet_media_api.g.dart',
    kotlinOut:
        '../duet_media_android/android/src/main/kotlin/ni/devotion/duet_media/DuetMediaApi.g.kt',
    kotlinOptions: KotlinOptions(package: 'ni.devotion.duet_media'),
    swiftOut:
        '../duet_media_ios/ios/duet_media_ios/Sources/duet_media_ios/DuetMediaApi.g.swift',
  ),
)
// ---------------------------------------------------------------------------
// Enums
// ---------------------------------------------------------------------------
enum ApiLensDirection { front, back, external_ }

enum ApiResolutionPreset { sd480, hd720, fhd1080, uhd2160 }

enum ApiCameraModeType { single, dual }

enum ApiAutoCaptureType { timed, frameInterval }

/// Actions to run automatically when object detection fires (debounced).
/// Any combination may be enabled; each action targets the camera whose
/// analyzer detected.
class ApiDetectionActionConfig {
  ApiDetectionActionConfig({
    this.takePhoto,
    this.startRecording,
    this.startStreaming,
    this.photoOutputDirectory,
    this.videoOutputDirectory,
    this.recordingDurationMs,
  });

  /// Capture a still photo (default false).
  final bool? takePhoto;

  /// Start video recording (default false). No-op while already recording.
  final bool? startRecording;

  /// Stream JPEG frames from the detecting camera (default false).
  final bool? startStreaming;

  /// Directory for auto-captured photos. Null uses the platform cache.
  final String? photoOutputDirectory;

  /// Directory for auto-recorded videos. Null uses the platform cache.
  final String? videoOutputDirectory;

  /// Auto-stop window for detection-triggered recording; each new detection
  /// extends it. Null records until [DuetMediaHostApi.stopRecording].
  final int? recordingDurationMs;

  /// JPEG quality 1–100 for auto-captured photos. Null uses the platform
  /// default.
  final int? photoJpegQuality;

  /// Minimum interval between auto-captured photos. Null falls back to the
  /// event debounce, i.e. at most one photo per detection event.
  final int? photoIntervalMs;

  /// Hard cap on a detection-triggered recording's total length. Unlike
  /// [recordingDurationMs] (a sliding window that re-detections extend),
  /// extensions can never push past this. Null means uncapped.
  final int? maxRecordingDurationMs;

  /// Video encoding bitrate in bits/second for detection-triggered
  /// recordings. Null uses the platform default.
  final int? videoBitrate;
}

/// Binds one raw model class id to its own action set (F2.4). Carried in
/// [ApiFrameAnalysisConfig.classActions]; when the winning detection's
/// class has an entry, that entry's [actions] replace the config-level
/// default for the event.
class ApiClassActionOverride {
  ApiClassActionOverride({required this.classId, required this.actions});

  /// Raw model class id (COCO 90-slot index) this override applies to.
  final int classId;

  /// Actions to run when this class wins a detection event. An all-false
  /// set silences the class (no event fires for it) even when the default
  /// actions would have triggered.
  final ApiDetectionActionConfig actions;
}

/// Composited dual recording (F3.1): both cameras encoded into ONE
/// output file, composited natively into a single encoder surface.
/// Android-only for now (GL compositor; the iOS Metal stage is gated on
/// physical-device validation). Composited recordings use the MediaCodec
/// engine and carry the microphone sound.
class ApiCompositeConfig {
  ApiCompositeConfig({
    required this.layout,
    this.pipPosition,
    this.pipFraction,
    this.frontIsMain,
  });

  /// 'pictureInPicture' (one camera full-canvas, the other inset) or
  /// 'sideBySide' (vertical split, each camera half the canvas).
  final String layout;

  /// Inset corner for pictureInPicture: 'topLeft', 'topRight',
  /// 'bottomLeft' or 'bottomRight' (default bottomRight).
  final String? pipPosition;

  /// Inset width as a fraction of the canvas width (0.15-0.5,
  /// default 0.3).
  final double? pipFraction;

  /// When true the FRONT camera is the main/full canvas and the back is
  /// the inset (or left half). Default false: back is main.
  final bool? frontIsMain;
}

/// Keeps a recording alive while the app is in the background
/// (Android only).
///
/// Android denies camera access to background apps, so surviving a
/// backgrounding requires a foreground service with a visible, ongoing
/// notification — the fields below configure it. The service is started
/// when recording starts (Android 12+ forbids starting a camera-type
/// service from the background) and stopped when it ends.
///
/// The host app must declare the permissions; see the plugin README.
/// iOS ignores this: AVFoundation suspends capture on backgrounding with
/// no exemption available, so a recording is finalized instead of
/// continued.
class ApiBackgroundRecordingConfig {
  ApiBackgroundRecordingConfig({
    required this.notificationTitle,
    this.notificationText,
    this.notificationIcon,
  });

  /// Title of the ongoing notification.
  final String notificationTitle;

  /// Body text of the ongoing notification.
  final String? notificationText;

  /// Name of a drawable in the host app to use as the notification's
  /// small icon (e.g. 'ic_recording'). Falls back to a system camera
  /// icon when null or unresolvable.
  final String? notificationIcon;
}

/// Which camera stream(s) frame analysis runs on.
///
/// In single mode, analysis runs only when the active camera's lens matches
/// ([both] always matches). In dual mode, each selected stream gets its own
/// analyzer instance.
enum ApiDetectionCamera { back, front, both }

// ---------------------------------------------------------------------------
// Data classes
// ---------------------------------------------------------------------------

class ApiCameraDescription {
  ApiCameraDescription({
    required this.id,
    required this.lensDirection,
    required this.sensorOrientation,
    this.minZoom,
    this.maxZoom,
  });

  final String id;
  final ApiLensDirection lensDirection;
  final int sensorOrientation;

  /// Minimum zoom ratio the camera supports (< 1.0 on ultra-wide-capable
  /// devices). Null when the platform did not report a range.
  final double? minZoom;

  /// Maximum zoom ratio the camera supports. Null when the platform did
  /// not report a range. Lets pinch-to-zoom UIs clamp and show a slider
  /// range instead of discovering the limit by silent native clamping.
  final double? maxZoom;

  /// Minimum exposure-compensation offset in EV stops (typically
  /// negative). Null when the camera does not support compensation.
  final double? minExposureOffset;

  /// Maximum exposure-compensation offset in EV stops. Null when the
  /// camera does not support compensation.
  final double? maxExposureOffset;

  /// Smallest EV increment the camera applies (Android
  /// CONTROL_AE_COMPENSATION_STEP). Null on platforms with continuous
  /// bias (iOS) or when unsupported.
  final double? exposureOffsetStep;

  /// Whether the camera has a flash unit usable for stills and torch.
  final bool? hasFlash;

  /// Highest frame rate the camera sustains in a normal capture session
  /// (F3.2) — the ceiling for `ApiResolutionConfig.fps`. Null when the
  /// platform did not report frame-rate ranges.
  final int? maxFps;

  /// Highest frame rate reachable through the platform's dedicated
  /// high-speed (slow-motion) capture path — Android's constrained
  /// high-speed session, iOS's high-frame-rate formats. Null when the
  /// camera has none. Not selectable through this plugin: reported so
  /// apps can tell "this device cannot" from "this plugin caps at
  /// [maxFps]".
  final int? maxHighSpeedFps;

  /// The physical sensors behind this camera, when it is a logical
  /// multi-camera (roadmap N4).
  ///
  /// Android only, and usually the reason a phone with four visible
  /// lenses reports two cameras: a Pixel 7 Pro hides five back sensors
  /// behind logical id `0`. These ids are NOT usable with this plugin's
  /// camera-id parameters — they are reported so an app can tell "this
  /// device has one back camera" from "this device has five back sensors
  /// presented as one".
  ///
  /// Empty when the camera is not a logical multi-camera, and on Apple
  /// platforms, where every lens is already its own camera.
  final List<String>? physicalCameraIds;
}

class ApiCameraMode {
  ApiCameraMode({
    required this.type,
    this.cameraId,
    this.frontCameraId,
    this.backCameraId,
  });

  final ApiCameraModeType type;
  final String? cameraId;
  final String? frontCameraId;
  final String? backCameraId;
}

class ApiResolutionConfig {
  ApiResolutionConfig({
    required this.preset,
    required this.fps,
    this.stabilization,
  });

  final ApiResolutionPreset preset;

  /// Target frame rate. Android pins CONTROL_AE_TARGET_FPS_RANGE to the
  /// closest supported range; iOS sets activeVideoMin/MaxFrameDuration
  /// when the chosen format supports it.
  final int fps;

  /// Video stabilization: 'off', 'standard', 'cinematic' or 'auto'
  /// (null = auto, the historical behavior). Android has no cinematic
  /// tier — 'cinematic' maps to stabilization ON.
  final String? stabilization;
}

/// One combination of cameras the device can stream simultaneously.
///
/// A class rather than a bare `List<List<String>>` because Pigeon does
/// not carry nested generic lists across every platform cleanly, and
/// because the shape is worth naming: each set is a combination that the
/// platform guarantees, not a pool to pick any N from.
class ApiConcurrentCameraSet {
  ApiConcurrentCameraSet({required this.cameraIds});

  final List<String> cameraIds;
}

class ApiDeviceCapabilities {
  ApiDeviceCapabilities({
    required this.supportsDualCamera,
    required this.maxSingleResolution,
    required this.cameras,
    this.maxDualResolution,
    this.supportsObjectDetection,
    this.maxConcurrentCameras,
    this.concurrentCameraSets,
  });

  final bool supportsDualCamera;
  final ApiResolutionPreset maxSingleResolution;
  final ApiResolutionPreset? maxDualResolution;
  final List<ApiCameraDescription> cameras;

  /// Whether model-backed object detection can run in this build.
  ///
  /// Nullable for wire compatibility: an older host that predates this
  /// field sends nothing, and the Dart side treats absent as false rather
  /// than failing to decode.
  ///
  /// False is a statement about the BUILD, not the device — an app that
  /// omits `duet_media_detection` does not ship the TFLite runtime, so
  /// `startFrameAnalysis(modelPath: ...)` will report it unavailable while
  /// motion, human and low-light analysis keep working.
  final bool? supportsObjectDetection;

  /// How many cameras this device can stream at once (roadmap N4).
  ///
  /// At least 1 — every device with a camera can run one. Measured on a
  /// Galaxy Tab Active5 Pro: three cameras, `maxConcurrentCameras` 1,
  /// because the platform advertises no concurrent combination at all.
  /// **The camera count says nothing about this number**, which is
  /// exactly why it is reported separately.
  ///
  /// Nullable for wire compatibility; absent means "not reported" and
  /// the Dart side falls back to deriving it from [supportsDualCamera].
  final int? maxConcurrentCameras;

  /// Which specific combinations can run together, when the platform
  /// enumerates them (Android's `getConcurrentCameraIds()`).
  ///
  /// Empty on iOS and macOS, which expose no equivalent enumeration —
  /// there [maxConcurrentCameras] is the only answer available. Empty on
  /// Android too when the device advertises no concurrent support.
  final List<ApiConcurrentCameraSet>? concurrentCameraSets;
}

class ApiTextureIds {
  ApiTextureIds({
    required this.primary,
    this.secondary,
    this.primaryOrientation,
    this.secondaryOrientation,
    this.primaryWidth,
    this.primaryHeight,
    this.secondaryWidth,
    this.secondaryHeight,
  });

  final int primary;
  final int? secondary;

  /// Clockwise rotation in degrees to apply to the primary texture
  /// for correct orientation (0, 90, 180, 270).
  final int? primaryOrientation;

  /// Clockwise rotation in degrees for the secondary texture.
  final int? secondaryOrientation;

  /// Resolution width of the primary camera stream.
  final int? primaryWidth;

  /// Resolution height of the primary camera stream.
  final int? primaryHeight;

  /// Resolution width of the secondary camera stream.
  final int? secondaryWidth;

  /// Resolution height of the secondary camera stream.
  final int? secondaryHeight;
}

class ApiAutoCaptureConfig {
  ApiAutoCaptureConfig({required this.type, this.intervalMs, this.frameCount});

  final ApiAutoCaptureType type;
  final int? intervalMs;
  final int? frameCount;
}

/// Configuration for JPEG frame streaming (manual or detection-triggered).
class ApiStreamConfig {
  ApiStreamConfig({
    this.fps,
    this.jpegQuality,
    this.maxWidth,
    this.durationMs,
    this.live,
  });

  /// Target frames per second (default 5).
  final int? fps;

  /// JPEG compression quality 1–100 (default 70).
  final int? jpegQuality;

  /// Longest-side cap in pixels; frames are downscaled to fit (default 640).
  final int? maxWidth;

  /// For detection-triggered streaming: stop this long after the last
  /// triggering detection. Null streams until `stopStreaming` (default 10s).
  final int? durationMs;

  /// For MANUAL streaming: which camera(s) to stream (default back).
  /// In dual mode, [ApiDetectionCamera.both] streams both cameras
  /// concurrently — frames are distinguished by [ApiStreamFrame.cameraId].
  /// Ignored for detection-triggered streams, which always follow the
  /// detecting camera.
  final ApiDetectionCamera? camera;

  /// Size, aspect ratio and quality of the live frames. Null keeps the
  /// behaviour from before this field existed: [maxWidth] caps the frames
  /// the analysis path produces (320x240 on Android).
  final ApiLiveFrameConfig? live;
}

/// Size, aspect ratio and JPEG quality of streamed live frames.
///
/// The platform picks the camera output closest to the request, crops it
/// to [aspectRatio] around the centre and scales it down to the bound.
/// It never scales up, so a frame can be smaller than asked for. Each
/// [ApiStreamFrame] reports the size actually delivered.
class ApiLiveFrameConfig {
  ApiLiveFrameConfig({
    this.longEdge,
    this.maxWidth,
    this.maxHeight,
    this.aspectRatio,
    this.jpegQuality,
  });

  /// Longest side of the frame in pixels. Null when a width and height
  /// bound is used instead.
  final int? longEdge;

  /// Width bound in pixels, used together with [maxHeight].
  final int? maxWidth;

  /// Height bound in pixels, used together with [maxWidth].
  final int? maxHeight;

  /// Width over height, in sensor orientation. Null keeps the camera
  /// output's own ratio.
  final double? aspectRatio;

  /// JPEG compression quality 1-100 (default 70).
  final int? jpegQuality;
}

/// A single streamed camera frame, JPEG-compressed.
class ApiStreamFrame {
  ApiStreamFrame({
    required this.jpegBytes,
    required this.width,
    required this.height,
    this.rotationDegrees,
    this.cameraId,
    this.timestampMs,
    this.sourceWidth,
    this.sourceHeight,
    this.droppedFrames,
  });

  final Uint8List jpegBytes;

  /// Dimensions of the encoded JPEG (after any downscale).
  final int width;
  final int height;

  /// Clockwise rotation to apply for upright display (0/90/180/270).
  final int? rotationDegrees;

  final String? cameraId;

  /// Capture timestamp, epoch milliseconds.
  final int? timestampMs;

  /// Size of the camera output this frame was cut from, before the crop
  /// and scale. Null on platforms that do not report it.
  final int? sourceWidth;
  final int? sourceHeight;

  /// Frames the stream dropped since it started because the encoder was
  /// still busy with a newer one (latest wins). Null when not reported.
  final int? droppedFrames;
}

class ApiFrameAnalysisConfig {
  ApiFrameAnalysisConfig({
    this.skipFrames,
    this.enableHumanDetection,
    this.motionThreshold,
    this.motionDeadZone,
    this.modelPath,
    this.detectionThreshold,
    this.actions,
    this.debounceMs,
    this.stream,
    this.analysisThreads,
    this.modelOnMotionOnly,
    this.modelKeepAliveMs,
    this.powerProfile,
    this.analysisDutyOnMs,
    this.analysisDutyOffMs,
  });

  /// Process every Nth frame (default 3 = ~10fps at 30fps capture).
  final int? skipFrames;

  /// Whether to run human shape detection (heavier, ~5-15ms).
  final bool? enableHumanDetection;

  /// Motion sensitivity 0.0–1.0 (default 0.05 = 5% pixel change).
  final double? motionThreshold;

  /// Pixel diff threshold to ignore sensor noise (default 15).
  final int? motionDeadZone;

  /// Absolute path to a TFLite object-detection model. When set, native runs
  /// the model on analyzed frames (in addition to motion). Null disables it.
  final String? modelPath;

  /// Minimum detection score (0.0–1.0, default 0.5) to report/act on.
  final double? detectionThreshold;

  /// Actions to auto-trigger when an object is detected. Null or all-false
  /// triggers nothing (analysis results still stream to Dart). Classes
  /// listed in [classActions] use their override instead of this set.
  final ApiDetectionActionConfig? actions;

  /// Per-class action overrides (F2.4): the winning detection's class id
  /// picks its entry here, falling back to [actions] when absent — e.g.
  /// "person records, dog takes a photo". The event debounce stays global
  /// across classes. Null or empty applies [actions] to every class.
  final List<ApiClassActionOverride>? classActions;

  /// Minimum interval between auto-triggered action events (default 3000ms).
  final int? debounceMs;

  /// Streaming parameters used when [actions] enables `startStreaming`.
  final ApiStreamConfig? stream;

  /// Camera stream(s) to analyze. Defaults to [ApiDetectionCamera.back].
  final ApiDetectionCamera? camera;

  /// Raw COCO class ids to report/act on. The native side picks the
  /// highest-scoring detection whose class is in this list, ignoring others.
  /// Null or empty accepts every class.
  final List<int>? allowedClassIds;

  /// Number of consecutive analyzed frames the same class must appear in
  /// before it is reported or triggers [actions] (default 1). Raising
  /// this suppresses single-frame misclassifications.
  final int? consecutiveHits;

  /// Acceleration preference for the detector: 'cpu' skips XNNPACK, any
  /// other value tries XNNPACK and falls back to the CPU when it rejects
  /// the model. The one in use is reported via
  /// ApiCameraPerfStats.activeDelegate.
  final String? preferredDelegate;

  /// Adaptive analysis cadence (P2.4). When set (0.05-0.9), skipFrames
  /// becomes the FLOOR and the analyzer auto-tunes the effective skip so
  /// the analysis worker's busy fraction stays near this target — e.g.
  /// 0.5 keeps analysis to about half of wall time regardless of model
  /// speed or thermal throttling. Null keeps the fixed skipFrames.
  final double? analysisLoadTarget;

  /// Average-luminance threshold (0.0–1.0, default 0.15) below which a
  /// frame is reported as low-light. Detection models are unreliable in
  /// the dark; callers can surface a warning or switch behavior.
  final double? lowLightThreshold;

  /// Maximum detections reported per analyzed frame (bounding boxes and
  /// the winner scan). Clamped to 1-64 by the platforms; null keeps the
  /// historical default of 16. The model's own post-process cap (often
  /// 25) still applies underneath.
  final int? maxDetections;

  /// Duty-cycled analysis (roadmap P5.4): analyse for this many ms,
  /// then idle for [analysisDutyOffMs] before analysing again. Null (or
  /// a non-positive off period) analyses continuously.
  final int? analysisDutyOnMs;

  /// Idle span of the duty cycle; see [analysisDutyOnMs].
  final int? analysisDutyOffMs;

  /// Power profile name ('eco', 'balanced' or 'performance'). Only
  /// 'eco' changes platform behavior today: it biases the thermal
  /// ladder one rung earlier, so analysis cadence and stream fps are
  /// shed before the device is hot rather than after. The other knobs a
  /// profile implies are resolved in Dart.
  final String? powerProfile;

  /// Runs the object-detection model only on frames where motion was
  /// detected (roadmap P5.1). Null/false keeps the historical behavior
  /// of inferring on every analyzed frame.
  ///
  /// Motion costs ~0.7 ms; inference costs tens of ms, so a static
  /// scene otherwise pays full inference to find nothing. While the
  /// scene is still, the previous frame's detections are replayed —
  /// nothing moved, so they remain the best estimate — and detection
  /// ACTIONS fire only on frames that actually ran inference.
  final bool? modelOnMotionOnly;

  /// Longest gap between forced inferences when [modelOnMotionOnly] is
  /// on (default 5000 ms). Bounds how long a subject that arrived
  /// without tripping the motion threshold can go unnoticed, and how
  /// stale a replayed detection set can get.
  final int? modelKeepAliveMs;

  /// Caps the inference thread pool (1-8); null uses the platform's auto
  /// policy — min(4, cores/2), floor 2.
  ///
  /// Inference dominates this pipeline's power draw, and on big.LITTLE
  /// phones each extra thread parks another big core at high clock, so
  /// this is the strongest single lever against sustained heat. Dual mode
  /// runs two pools at once. Applied at model load.
  final int? analysisThreads;
}

/// One detected object with its bounding box.
///
/// Box coordinates are normalized to `[0,1]` relative to the analyzed frame
/// in sensor orientation (the same space the preview texture is rendered
/// from), ymin/xmin top-left, ymax/xmax bottom-right. An overlay drawn in
/// texture space — inside the preview's rotation/mirror transform — can use
/// them directly.
class ApiDetectionBox {
  ApiDetectionBox({
    required this.classId,
    required this.score,
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
  });

  /// Raw model class id (COCO 90-slot index).
  final int classId;

  /// Detection confidence (0.0–1.0).
  final double score;

  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;
}

class ApiAnalysisResult {
  ApiAnalysisResult({
    required this.motionDetected,
    required this.changePercentage,
    required this.humanDetected,
    required this.humanConfidence,
    required this.objectDetected,
    required this.objectScore,
    this.objectClassId,
    this.lensDirection,
    this.cameraId,
  });

  final bool motionDetected;
  final double changePercentage;
  final bool humanDetected;
  final double humanConfidence;

  /// Whether the TFLite model detected an object above threshold.
  final bool objectDetected;

  /// Raw model class id of the top detected object (COCO 90-slot index).
  /// Mapped to a typed enum on the Dart side — natives stay label-free.
  final int? objectClassId;

  /// Score of the top detected object (0.0–1.0).
  final double objectScore;

  /// Lens of the camera stream this result came from. Lets callers tell
  /// streams apart when [ApiDetectionCamera.both] is configured.
  final ApiLensDirection? lensDirection;

  /// Platform id of the source camera.
  final String? cameraId;

  /// Average frame luminance, 0.0 (black) – 1.0 (white).
  final double? luminance;

  /// Whether [luminance] is below the configured low-light threshold.
  final bool? lowLight;

  /// All detections above threshold from the analyzed frame (capped
  /// natively, currently at 16), sorted by descending score. Null when the
  /// TFLite detector is not active. Enables live bounding-box overlays;
  /// the legacy top-1 fields above remain for cheap consumers.
  final List<ApiDetectionBox>? detections;
}

/// Rolling analysis-path measurements for one camera stream (P0 roadmap).
/// All timing values are exponential moving averages in microseconds.
class ApiCameraPerfStats {
  ApiCameraPerfStats({
    required this.cameraId,
    required this.analyzedFrames,
    required this.droppedFrames,
    required this.analyzedFps,
    required this.stagingCopyUs,
    required this.nativeAnalysisUs,
  });

  final String cameraId;

  /// Frames fully analyzed since analysis started.
  final int analyzedFrames;

  /// Frames skipped by the latest-wins gate because the worker was busy —
  /// the honest "model is slower than the requested cadence" signal.
  final int droppedFrames;

  /// Analyzed frames per second (EMA).
  final double analyzedFps;

  /// Camera-thread staging copy cost (EMA, µs; 0 on zero-copy platforms).
  final double stagingCopyUs;

  /// Worker-thread analysis cost — motion + human + model (EMA, µs).
  final double nativeAnalysisUs;

  /// Delegate the detector runs on ('xnnpack'/'cpu'; 'none' when
  /// no model is loaded).
  final String? activeDelegate;

  /// The skip currently in effect: equals the configured skipFrames when
  /// fixed, or the auto-tuned value when analysisLoadTarget is set.
  final int? effectiveSkipFrames;
}

class ApiCaptureEvent {
  ApiCaptureEvent({
    required this.type,
    this.filePath,
    this.cameraId,
    this.stateName,
    this.message,
    this.code,
    this.thumbnailPath,
    this.reason,
    this.hasAudio,
  });

  final String type;
  final String? filePath;
  final String? cameraId;

  /// For videoFileReady: path of a JPEG poster frame generated from the
  /// finalized recording (F3.5). Null when generation failed or the
  /// platform does not produce one.
  final String? thumbnailPath;
  final String? stateName;
  final String? message;
  final String? code;

  /// For error events of a lost or refused camera: the typed cause, one of
  /// the `DuetCameraLossReason` names (for example `disconnected`, `inUse`,
  /// `disabled`). Null for every other event.
  final String? reason;

  /// For videoFileReady: true when the finished file holds the microphone
  /// sound (an audio track with samples). Null reads as false.
  final bool? hasAudio;
}

// ---------------------------------------------------------------------------
// Host API — Dart → Native
// ---------------------------------------------------------------------------

@HostApi()
abstract class DuetMediaHostApi {
  String getPlatformName();

  /// Async so camera-characteristics enumeration can run off the platform
  /// main thread — a synchronous handler would block it for tens of ms and
  /// drop preview frames when queried while previewing.
  @asyncCallback
  ApiDeviceCapabilities queryDeviceCapabilities();

  /// [previewEnabled] false builds an analysis-only session: the capture
  /// session never targets the preview surface, so the camera produces
  /// only the analysis stream (roadmap P5.6). Android single-camera
  /// only — iOS feeds preview and analysis from one video output, so
  /// there is nothing to switch off there.
  @asyncCallback
  ApiTextureIds initialize(
    ApiCameraMode mode,
    ApiResolutionConfig? primaryResolution,
    ApiResolutionConfig? secondaryResolution,
    bool? previewEnabled,
  );

  @asyncCallback
  void startPreview();

  /// Switches a single-camera session to [cameraId] in place: the texture,
  /// preview surface, and session survive, so the UI never goes black and
  /// no re-initialize is needed. Frame analysis and streaming are stopped
  /// (their configuration is lens-specific); restart them after the switch.
  /// Rejected with `unsupported` while recording and in dual mode (a dual
  /// session already runs both cameras), and with `no_camera` for an
  /// unknown id.
  @asyncCallback
  void switchCamera(String cameraId);

  /// Rolling analysis-path measurements per analyzing camera (empty while
  /// no frame analysis runs). Cheap lock-free snapshots — poll at ~1 Hz
  /// for perf overlays and the benchmark harness.
  @asyncCallback
  List<ApiCameraPerfStats> getPerfStats();

  /// [videoBitrate] is bits/second (null = platform default); recording
  /// stops automatically after [maxDurationMs] when set, emitting the usual
  /// file-ready events. [audioEnabled] false records video-only (null=true);
  /// otherwise every file carries the microphone sound, both files in dual
  /// mode, and the videoFileReady event says so in hasAudio.
  /// [videoCodec] is 'h264' (default) or 'hevc' (F3.3 — roughly half the
  /// file size at equal quality; Android falls back to H.264 below
  /// API 24).
  /// [engine] selects the Android recording backend (P3.4 spike):
  /// null/'mediaRecorder' is the production default; 'mediaCodec' opts
  /// into the experimental MediaCodec+MediaMuxer engine (sound included) with
  /// gapless pause (single-camera only; dual falls back with an info
  /// event). iOS ignores it — AVAssetWriter already provides per-frame
  /// control.
  /// [timelapseSpeed] (>= 1.0, F3.2) records a timelapse: playback runs
  /// that many times faster than wall time. Timelapse recordings are
  /// video-only — [audioEnabled] is ignored (sped-up audio is noise).
  /// Null records in real time.
  /// [background] keeps the recording running while the app is
  /// backgrounded via an Android foreground service; null (default)
  /// stops with the app. iOS ignores it — see
  /// [ApiBackgroundRecordingConfig].
  @asyncCallback
  void startRecording(
    String? outputDirectory,
    int? videoBitrate,
    int? maxDurationMs,
    bool? audioEnabled,
    String? videoCodec,
    String? engine,
    double? timelapseSpeed,
    ApiCompositeConfig? composite,
    ApiBackgroundRecordingConfig? background,
  );

  @asyncCallback
  void pauseRecording();

  @asyncCallback
  void resumeRecording();

  @asyncCallback
  void stopRecording();

  @asyncCallback
  void stopPreview();

  @asyncCallback
  void disposeCamera();

  /// [jpegQuality] is 1–100 (null = platform default).
  @asyncCallback
  /// [flashMode] is 'off', 'auto' or 'always' (null keeps off) — one-shot
  /// flash for this still only, independent of the torch state.
  String takePicture(String? cameraId, int? jpegQuality, String? flashMode);

  void startAutoCapture(ApiAutoCaptureConfig config);

  void stopAutoCapture();

  /// Starts native-side frame analysis (motion + optional human detection).
  ///
  /// Results are delivered via [DuetMediaFlutterApi.onAnalysisResult]
  /// without sending pixel data across the channel. Async because it loads
  /// the TFLite model from [ApiFrameAnalysisConfig.modelPath].
  @asyncCallback
  void startFrameAnalysis(ApiFrameAnalysisConfig config);

  /// Stops native-side frame analysis.
  @asyncCallback
  void stopFrameAnalysis();

  /// Suspends or resumes frame analysis without discarding the loaded
  /// model or analyzer state (roadmap P5.5). A suspended analyzer drops
  /// frames at the cheapest possible gate; resuming is immediate.
  @asyncCallback
  void setAnalysisSuspended(bool suspended);

  /// Copies a finished capture into the device gallery (F3.4):
  /// Android inserts into MediaStore (Pictures/<album> or
  /// Movies/<album>, scoped storage — no permission needed on API 29+),
  /// iOS adds to the photo library (requires
  /// NSPhotoLibraryAddUsageDescription). Photos get GPS EXIF written
  /// when [latitude]/[longitude] are provided; on iOS the location is
  /// attached at the PhotoKit level for videos too. Returns the gallery
  /// identifier (content URI / PHAsset localIdentifier). The source
  /// file is left in place.
  @asyncCallback
  String saveToGallery(
    String filePath,
    String? album,
    double? latitude,
    double? longitude,
  );

  /// Hot-swaps the object-detection model on every active analyzer without
  /// restarting analysis (F2.5). The load runs on the analyzer's worker
  /// thread; motion detection and frame delivery continue on the old model
  /// until the swap completes, and a failed load keeps the old model
  /// running (the native swap is atomic) while the future rejects with
  /// `model_load_failed`. Rejects with `no_analysis` when no analyzer is
  /// active. The consecutive-hit filter resets — class ids change meaning
  /// with the model.
  @asyncCallback
  void setDetectionModel(String modelPath);

  /// Starts streaming JPEG frames to [DuetMediaFlutterApi.onStreamFrame],
  /// independent of detection. Replaces any active stream config, so a
  /// running stream changes its settings by calling this again. On
  /// Android a change that needs a different camera output size
  /// reconfigures the capture session once; Apple platforms never do.
  @asyncCallback
  void startStreaming(ApiStreamConfig config);

  /// Stops frame streaming (manual or detection-triggered).
  @asyncCallback
  void stopStreaming();

  /// Turns the torch on/off. [cameraId] selects the camera in dual mode
  /// (null = the camera that has a torch, typically back). No-op with an
  /// error event if the camera has no flash unit.
  @asyncCallback
  void setTorch(bool enabled, String? cameraId);

  /// Sets the zoom level (1.0 = no zoom) clamped to the camera's supported
  /// range. [cameraId] selects the camera in dual mode (null = primary).
  /// [rampDurationMs] animates the zoom to [zoom] over that duration
  /// (iOS ramps natively; Android steps the repeating request) instead
  /// of jumping. Null/0 keeps the instant behavior. The future resolves
  /// when the ramp has STARTED, not when it lands.
  @asyncCallback
  void setZoom(double zoom, String? cameraId, int? rampDurationMs);

  /// Sets the exposure-compensation offset in EV stops, clamped (and on
  /// Android quantized to the compensation step) to the camera's
  /// supported range — see ApiCameraDescription.min/maxExposureOffset.
  /// 0.0 resets to default exposure.
  @asyncCallback
  void setExposureOffset(double offset, String? cameraId);

  /// Locks ('locked') or releases ('auto') the focus at its current lens
  /// position. Locking holds focus through scene changes until released
  /// or a new focus point is set.
  @asyncCallback
  void setFocusMode(String mode, String? cameraId);

  /// Locks ('locked') or releases ('auto') the auto-exposure at its
  /// current values.
  @asyncCallback
  void setExposureMode(String mode, String? cameraId);

  /// Sets the auto-focus/metering point in normalized preview coordinates
  /// (0.0–1.0, x right, y down, relative to the upright preview). Null
  /// coordinates reset to continuous auto-focus. [cameraId] selects the
  /// camera in dual mode (null = primary).
  @asyncCallback
  void setFocusPoint(double? x, double? y, String? cameraId);

  /// Sets the auto-exposure metering point (same coordinate contract as
  /// [setFocusPoint]); null coordinates reset to default metering.
  @asyncCallback
  void setExposurePoint(double? x, double? y, String? cameraId);
}

// ---------------------------------------------------------------------------
// Flutter API — Native → Dart (replaces EventChannel)
// ---------------------------------------------------------------------------

@FlutterApi()
abstract class DuetMediaFlutterApi {
  @asyncCallback
  void onCaptureEvent(ApiCaptureEvent event);

  /// Called from native with motion/human detection results.
  /// No pixel data — only small result struct.
  @asyncCallback
  void onAnalysisResult(ApiAnalysisResult result);

  /// Called from native with a JPEG-compressed camera frame while
  /// streaming is active (manual or detection-triggered).
  @asyncCallback
  void onStreamFrame(ApiStreamFrame frame);

  /// Called from native when the display rotation changes (0/90/180/270),
  /// and once on startup. Combine with the per-camera sensor orientation to
  /// keep previews upright across device rotation:
  /// back camera: (sensorOrientation - rotation + 360) % 360,
  /// front camera: (sensorOrientation + rotation) % 360 (then mirrored).
  @asyncCallback
  void onDeviceOrientationChanged(int displayRotationDegrees);
}
