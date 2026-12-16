#if os(macOS)

import AVFoundation
import Foundation

/// Builds the photo settings for a detection-triggered capture.
///
/// When [jpegQuality] (1–100) is provided and [photoOutput] supports the
/// JPEG codec, an explicit JPEG format with `AVVideoQualityKey` set to
/// quality/100 is requested. A nil or out-of-range quality — or an output
/// without JPEG support — falls back to the platform-default settings.
func detectionPhotoSettings(
    for photoOutput: AVCapturePhotoOutput, jpegQuality: Int64?
) -> AVCapturePhotoSettings {
    guard let quality = jpegQuality,
          (1...100).contains(quality),
          photoOutput.availablePhotoCodecTypes.contains(.jpeg) else {
        return AVCapturePhotoSettings()
    }
    return AVCapturePhotoSettings(format: [
        AVVideoCodecKey: AVVideoCodecType.jpeg,
        AVVideoCompressionPropertiesKey: [
            AVVideoQualityKey: Double(quality) / 100.0
        ],
    ])
}

/// Returns [path] after making sure the directory exists (created with
/// intermediates on demand). Returns nil when [path] is nil or creation
/// fails, so callers fall back to the platform temp directory.
func ensureOutputDirectory(_ path: String?) -> String? {
    guard let path = path else { return nil }
    do {
        try FileManager.default.createDirectory(
            atPath: path, withIntermediateDirectories: true
        )
        return path
    } catch {
        return nil
    }
}

/// macOS camera sensors (built-in FaceTime cameras and USB webcams) deliver
/// upright frames: no sensor-to-display rotation is ever needed, matching a
/// sensor orientation of 0° in the Android convention the Dart layer
/// documents. This constant encodes that assumption.
let macSensorOrientationDegrees: Int64 = 0

/// Clockwise rotation (degrees) a consumer must apply to a sensor-oriented
/// frame so it displays upright, given the current display rotation. Uses
/// the same formulas the Dart layer documents (sensor-to-display delta):
///   back  — (sensorOrientation - displayRotation + 360) % 360
///   front — (sensorOrientation + displayRotation) % 360
/// On macOS both the sensor orientation and the display rotation are always
/// 0, so this always evaluates to 0 — kept as a function so the recording
/// and streaming call sites stay structurally identical to iOS.
func uprightRotationDegrees(
    lensDirection: ApiLensDirection, displayRotationDegrees: Int64
) -> Int64 {
    switch lensDirection {
    case .front:
        return (macSensorOrientationDegrees + displayRotationDegrees) % 360
    case .back, .external:
        return (macSensorOrientationDegrees - displayRotationDegrees + 360) % 360
    }
}

// MARK: - Camera Control Helpers
//
// macOS `AVCaptureDevice` exposes none of the mobile camera controls: no
// torch, no `videoZoomFactor`, and no focus/exposure points of interest.
// The control methods keep their full callback contract but always resolve
// with the documented error codes.

/// The error every torch call resolves with: macOS cameras have no torch.
func torchUnavailableError() -> PigeonError {
    PigeonError(
        code: "torch_unavailable",
        message: "The selected camera has no torch/flash unit",
        details: nil
    )
}

/// The error zoom/focus/exposure calls resolve with: macOS
/// `AVCaptureDevice` has no zoom factor or points of interest.
func controlUnsupportedError(_ control: String) -> PigeonError {
    PigeonError(
        code: "unsupported",
        message: "\(control) is not supported on macOS",
        details: nil
    )
}

/// Defines the interface for camera capture sessions.
protocol CameraSessionProtocol: AnyObject {
    /// Starts the camera preview (begins the AVCaptureSession).
    func startPreview()

    /// Starts recording video to files in the given directory.
    ///
    /// [videoBitrate] (bits/second; nil = platform default) is applied to the
    /// video encoder. [maxDurationMs] auto-stops the recording through the
    /// normal stopRecording path, so videoFileReady events still fire; nil
    /// records until stopRecording(). [audioEnabled] false records
    /// video-only (nil = true).
    func startRecording(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?
    )

    /// Pauses the current recording.
    func pauseRecording()

    /// Resumes a paused recording.
    func resumeRecording()

    /// Stops recording and finalizes the video files.
    func stopRecording()

    /// Stops the camera preview (stops the AVCaptureSession).
    func stopPreview()

    /// Switches the session to [cameraId] in place: the video input is
    /// swapped inside one begin/commitConfiguration, so the texture and
    /// session survive and the Flutter side never re-initializes. Frame
    /// analysis and streaming are stopped (their configuration is
    /// camera-specific). Fails with `unsupported` while recording and with
    /// `CAMERA_NOT_FOUND` for an unknown id.
    func switchCamera(
        to cameraId: String,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Captures a still photo from the specified camera. [jpegQuality]
    /// (1–100) requests an explicit JPEG quality; nil keeps the
    /// platform-default settings.
    func takePicture(
        cameraId: String?,
        jpegQuality: Int64?,
        completion: @escaping (Result<String, Error>) -> Void
    )

    /// Starts automatic photo capture with the given Pigeon configuration.
    func startAutoCapture(config: ApiAutoCaptureConfig)

    /// Stops automatic photo capture.
    func stopAutoCapture()

    /// Starts frame analysis with the given configuration.
    func startFrameAnalysis(config: ApiFrameAnalysisConfig, flutterApi: DuetMediaFlutterApi)

    /// Hot-swaps the detection model on every analyzer this session runs
    /// (F2.5) without restarting analysis. `completion` resolves once the
    /// load has completed on the worker(s): failure when no analyzer is
    /// active (`no_analysis`) or when the load failed on any analyzer
    /// (`model_load_failed`, and the previous model keeps running there).
    func setDetectionModel(
        modelPath: String,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Stops frame analysis.
    func stopFrameAnalysis()

    /// Suspends/resumes analysis without unloading the model (P5.5).
    func setAnalysisSuspended(_ suspended: Bool)

    /// Analysis measurements of the running camera, empty without analysis.
    func perfStats() -> [ApiCameraPerfStats]

    /// Starts (or replaces) JPEG frame streaming with the given configuration,
    /// independent of detection. Works without frame analysis being active.
    func startStreaming(config: ApiStreamConfig)

    /// Stops frame streaming (manual or detection-triggered).
    func stopStreaming()

    /// Always completes with `torch_unavailable` on macOS (no camera has a
    /// torch). The completion may fire from the session's queue.
    func setTorch(
        enabled: Bool, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Always completes with `unsupported` on macOS (`AVCaptureDevice` has
    /// no zoom factor).
    func setZoom(
        zoom: Double, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Always completes with `unsupported` on macOS (no focus point of
    /// interest).
    func setFocusPoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Always completes with `unsupported` on macOS (no exposure point of
    /// interest).
    func setExposurePoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Updates the current display rotation (always 0 on macOS), pushed by
    /// the plugin once at startup. Sessions read it at recording/stream start
    /// to compute the upright rotation. Thread-safe: called from the main
    /// thread, read from the camera/session queues.
    func setDisplayRotation(degrees: Int64)

    /// Releases all resources held by this session.
    ///
    /// NOTE: named `releaseSession` (not `release()`) because `NSObject`
    /// inherits an Obj-C `release` selector.
    func releaseSession()
}

#endif
