#if os(iOS)

import AVFoundation
import Foundation
import UIKit

/// Builds the photo settings for a detection-triggered capture.
///
/// When [jpegQuality] (1-100) is provided and [photoOutput] supports the
/// JPEG codec, an explicit JPEG format with `AVVideoQualityKey` set to
/// quality/100 is requested. A nil or out-of-range quality - or an output
/// without JPEG support - falls back to the platform-default settings.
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

/// Human-readable name for a capture session interruption reason, surfaced
/// to Dart in `camera_interrupted` error events.
func describeInterruptionReason(
    _ reason: AVCaptureSession.InterruptionReason?
) -> String {
    switch reason {
    case .videoDeviceNotAvailableInBackground:
        return "videoDeviceNotAvailableInBackground"
    case .audioDeviceInUseByAnotherClient:
        return "audioDeviceInUseByAnotherClient"
    case .videoDeviceInUseByAnotherClient:
        return "videoDeviceInUseByAnotherClient"
    case .videoDeviceNotAvailableWithMultipleForegroundApps:
        return "videoDeviceNotAvailableWithMultipleForegroundApps"
    case .videoDeviceNotAvailableDueToSystemPressure:
        return "videoDeviceNotAvailableDueToSystemPressure"
    case .none:
        return "unknown"
    @unknown default:
        return "unknown"
    }
}

/// iOS camera sensors are landscape-native: AVFoundation video data buffers
/// arrive oriented as if the device were held in landscapeRight, which maps
/// to a sensor orientation of 90 deg in the Android convention the Dart layer
/// documents. This constant encodes that assumption.
let iosSensorOrientationDegrees: Int64 = 90

/// Clockwise rotation (degrees) a consumer must apply to a sensor-oriented
/// frame so it displays upright, given the current display rotation. Uses
/// the same formulas the Dart layer documents (sensor-to-display delta):
///   back  - (sensorOrientation - displayRotation + 360) % 360
///   front - (sensorOrientation + displayRotation) % 360
/// e.g. the landscape-native back camera needs 90 deg in portrait.
func uprightRotationDegrees(
    lensDirection: ApiLensDirection, displayRotationDegrees: Int64
) -> Int64 {
    switch lensDirection {
    case .front:
        return (iosSensorOrientationDegrees + displayRotationDegrees) % 360
    case .back, .external:
        return (iosSensorOrientationDegrees - displayRotationDegrees + 360) % 360
    }
}

/// Tells [output] how the interface is held, so the next photo is upright.
/// Without it every photo counts as taken in portrait.
func orientPhotos(
    of output: AVCapturePhotoOutput, displayRotationDegrees: Int64
) {
    guard let connection = output.connection(with: .video),
          connection.isVideoOrientationSupported
    else { return }
    switch displayRotationDegrees {
    case 90: connection.videoOrientation = .landscapeRight
    case 180: connection.videoOrientation = .portraitUpsideDown
    case 270: connection.videoOrientation = .landscapeLeft
    default: connection.videoOrientation = .portrait
    }
}

/// Maps a normalized tap point from the upright preview (x right, y down,
/// {0,0} at the top-left of what the user sees) into AVFoundation's
/// point-of-interest space, which is fixed to the landscape-native sensor:
/// {0,0} is the sensor's top-left and {1,1} its bottom-right, regardless of
/// device orientation or output mirroring.
///
/// The preview is the sensor frame rotated `uprightRotationDegrees` clockwise
/// (90 deg for the back camera in portrait), with the front stream additionally
/// mirrored at its video connection. Inverting that pipeline:
///   1. Undo the clockwise rotation R - preview (x, y) -> buffer (u, v):
///      R=0 -> (x, y); R=90 -> (y, 1-x); R=180 -> (1-x, 1-y); R=270 -> (1-y, x).
///      For the back camera in portrait this is the standard
///      sensorPoint = (y, 1 - x) mapping.
///   2. Undo the horizontal mirror applied to front streams: u -> 1 - u
///      (point-of-interest coordinates are device-space; mirroring is an
///      output-stage transform that the user's tap has baked in).
func sensorPointOfInterest(
    normalizedX x: Double,
    normalizedY y: Double,
    lensDirection: ApiLensDirection,
    displayRotationDegrees: Int64,
    isMirrored: Bool
) -> CGPoint {
    let rotation = uprightRotationDegrees(
        lensDirection: lensDirection,
        displayRotationDegrees: displayRotationDegrees
    )
    let u: Double
    let v: Double
    switch rotation {
    case 90:
        u = y
        v = 1 - x
    case 180:
        u = 1 - x
        v = 1 - y
    case 270:
        u = 1 - y
        v = x
    default:
        u = x
        v = y
    }
    let unmirroredU = isMirrored ? 1 - u : u
    return CGPoint(
        x: min(max(unmirroredU, 0), 1),
        y: min(max(v, 0), 1)
    )
}

// MARK: - Camera Control Helpers (shared by both sessions)
//
// Device-level control mutations, identical for the single and dual
// sessions. Callers are responsible for queue confinement (each session
// invokes these on its own `sessionQueue`) and for resolving `cameraId`
// to a device.

/// Applies [enabled] to [device]'s torch. Fails with `torch_unavailable`
/// when the device has no torch (front cameras, typically).
func applyTorch(
    enabled: Bool, to device: AVCaptureDevice
) -> Result<Void, Error> {
    let mode: AVCaptureDevice.TorchMode = enabled ? .on : .off
    guard device.hasTorch, device.isTorchModeSupported(mode) else {
        return .failure(PigeonError(
            code: "torch_unavailable",
            message: "The selected camera has no torch/flash unit",
            details: nil
        ))
    }
    do {
        try device.lockForConfiguration()
        device.torchMode = mode
        device.unlockForConfiguration()
        return .success(())
    } catch {
        return .failure(error)
    }
}

/// Sets [device]'s zoom factor, clamped to
/// [minAvailableVideoZoomFactor, maxAvailableVideoZoomFactor].
func applyZoom(
    _ zoom: Double, to device: AVCaptureDevice
) -> Result<Void, Error> {
    let factor = max(
        device.minAvailableVideoZoomFactor,
        min(CGFloat(zoom), device.maxAvailableVideoZoomFactor)
    )
    do {
        try device.lockForConfiguration()
        device.videoZoomFactor = factor
        device.unlockForConfiguration()
        return .success(())
    } catch {
        return .failure(error)
    }
}

/// Sets [device]'s exposure-compensation bias (EV stops), clamped to
/// [minExposureTargetBias, maxExposureTargetBias]. iOS bias is
/// continuous - no step quantization.
func applyExposureOffset(
    _ offset: Double, to device: AVCaptureDevice
) -> Result<Void, Error> {
    let bias = max(
        device.minExposureTargetBias,
        min(Float(offset), device.maxExposureTargetBias)
    )
    do {
        try device.lockForConfiguration()
        device.setExposureTargetBias(bias, completionHandler: nil)
        device.unlockForConfiguration()
        return .success(())
    } catch {
        return .failure(error)
    }
}

/// Maps the host-API one-shot flash mode onto [settings] for [output]:
/// 'auto'/'always' request flash when the output supports it;
/// anything else (or an unsupported mode) keeps flash off.
func applyFlashMode(
    _ flashMode: String?,
    to settings: AVCapturePhotoSettings,
    output: AVCapturePhotoOutput
) {
    let requested: AVCaptureDevice.FlashMode
    switch flashMode {
    case "auto": requested = .auto
    case "always": requested = .on
    default: return
    }
    if output.supportedFlashModes.contains(requested) {
        settings.flashMode = requested
    }
}

/// Ramps [device]'s zoom to [zoom] over [durationMs] using the
/// native exponential ramp; the rate is derived from the current factor
/// so the ramp lands on schedule. Falls back to an instant set when the
/// distance is negligible.
func applyZoomRamp(
    _ zoom: Double, durationMs: Int64, to device: AVCaptureDevice
) -> Result<Void, Error> {
    let target = max(
        device.minAvailableVideoZoomFactor,
        min(CGFloat(zoom), device.maxAvailableVideoZoomFactor)
    )
    let current = device.videoZoomFactor
    let seconds = Double(durationMs) / 1000.0
    let octaves = abs(log2(Double(target / current)))
    guard seconds > 0, octaves > 0.001 else {
        return applyZoom(zoom, to: device)
    }
    do {
        try device.lockForConfiguration()
        // rate is in zoom-factor powers (octaves) per second.
        device.ramp(
            toVideoZoomFactor: target,
            withRate: Float(octaves / seconds)
        )
        device.unlockForConfiguration()
        return .success(())
    } catch {
        return .failure(error)
    }
}

/// Maps the config's stabilization request onto AVFoundation.
/// Nil/unknown keeps .auto - the historical behavior.
func stabilizationMode(
    from name: String?
) -> AVCaptureVideoStabilizationMode {
    switch name {
    case "off": return .off
    case "standard": return .standard
    case "cinematic": return .cinematic
    default: return .auto
    }
}

/// Extracts the recording's first frame into `<video>.thumb.jpg`.
/// Nil on any failure - the thumbnail is a convenience, never a
/// reason to degrade the videoFileReady event. Runs synchronously on the
/// caller (writer completion queues, post-recording).
func generateVideoThumbnail(for videoURL: URL) -> String? {
    let asset = AVAsset(url: videoURL)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    guard let cgImage = try? generator.copyCGImage(
        at: .zero, actualTime: nil
    ) else { return nil }
    let image = UIImage(cgImage: cgImage)
    guard let data = image.jpegData(compressionQuality: 0.8) else {
        return nil
    }
    let thumbURL = URL(fileURLWithPath: videoURL.path + ".thumb.jpg")
    do {
        try data.write(to: thumbURL)
        return thumbURL.path
    } catch {
        return nil
    }
}

/// Locks or releases [device]'s focus at the current lens position.
/// Best-effort: devices without the mode keep their behavior.
func applyFocusLock(
    _ locked: Bool, to device: AVCaptureDevice
) -> Result<Void, Error> {
    let mode: AVCaptureDevice.FocusMode =
        locked ? .locked : .continuousAutoFocus
    guard device.isFocusModeSupported(mode) else { return .success(()) }
    do {
        try device.lockForConfiguration()
        device.focusMode = mode
        device.unlockForConfiguration()
        return .success(())
    } catch {
        return .failure(error)
    }
}

/// Locks or releases [device]'s auto-exposure at its current values.
/// Best-effort: devices without the mode keep their behavior.
func applyExposureLock(
    _ locked: Bool, to device: AVCaptureDevice
) -> Result<Void, Error> {
    let mode: AVCaptureDevice.ExposureMode =
        locked ? .locked : .continuousAutoExposure
    guard device.isExposureModeSupported(mode) else { return .success(()) }
    do {
        try device.lockForConfiguration()
        device.exposureMode = mode
        device.unlockForConfiguration()
        return .success(())
    } catch {
        return .failure(error)
    }
}

/// Sets (or, with a nil [point], resets) [device]'s focus point of interest.
/// [point] must already be in AVFoundation's landscape sensor space - see
/// `sensorPointOfInterest`. The point is set before the mode change because
/// AVFoundation only honors it on the next focus-mode transition.
func applyFocusPoint(
    _ point: CGPoint?, to device: AVCaptureDevice
) -> Result<Void, Error> {
    do {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        guard let point = point else {
            // Reset: center point + continuous auto-focus, best effort -
            // devices without support keep their current behavior.
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5)
            }
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            } else if device.isFocusModeSupported(.autoFocus) {
                device.focusMode = .autoFocus
            }
            return .success(())
        }
        guard device.isFocusPointOfInterestSupported,
              device.isFocusModeSupported(.autoFocus) else {
            return .failure(PigeonError(
                code: "focus_point_unsupported",
                message: "The selected camera does not support a focus "
                    + "point of interest",
                details: nil
            ))
        }
        device.focusPointOfInterest = point
        device.focusMode = .autoFocus
        return .success(())
    } catch {
        return .failure(error)
    }
}

/// Same contract as `applyFocusPoint`, for the auto-exposure metering point.
func applyExposurePoint(
    _ point: CGPoint?, to device: AVCaptureDevice
) -> Result<Void, Error> {
    do {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        guard let point = point else {
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5)
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            } else if device.isExposureModeSupported(.autoExpose) {
                device.exposureMode = .autoExpose
            }
            return .success(())
        }
        guard device.isExposurePointOfInterestSupported,
              device.isExposureModeSupported(.autoExpose) else {
            return .failure(PigeonError(
                code: "exposure_point_unsupported",
                message: "The selected camera does not support an exposure "
                    + "point of interest",
                details: nil
            ))
        }
        device.exposurePointOfInterest = point
        device.exposureMode = .autoExpose
        return .success(())
    } catch {
        return .failure(error)
    }
}

/// Defines the interface for camera capture sessions (single or dual).
protocol CameraSessionProtocol: AnyObject {
    /// Starts the camera preview (begins the AVCaptureSession).
    func startPreview()

    /// Starts recording video to files in the given directory.
    ///
    /// [videoBitrate] (bits/second; nil = platform default) is applied to the
    /// video encoder - dual mode applies it to both writers. [maxDurationMs]
    /// auto-stops the recording through the normal stopRecording path, so
    /// videoFileReady events still fire; nil records until stopRecording().
    /// [audioEnabled] false records video-only (nil = true); otherwise every
    /// file carries the microphone, in dual mode both, which share the one
    /// microphone. A timelapse records no sound either way.
    func startRecording(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?, videoCodec: String?, timelapseSpeed: Double?
    )

    /// Pauses the current recording.
    func pauseRecording()

    /// Resumes a paused recording.
    func resumeRecording()

    /// Stops recording and finalizes the video files.
    func stopRecording()

    /// Stops a recording, whoever started it, and calls [completion] once its
    /// files are finished. The value is false when nothing was recording.
    func finishRecording(completion: @escaping (Bool) -> Void)

    /// Stops the camera preview (stops the AVCaptureSession).
    func stopPreview()

    /// Rolling analysis-path measurements per analyzing camera (empty
    /// while no analyzer runs). Lock-free snapshots - any thread.
    func perfStats() -> [ApiCameraPerfStats]

    /// Switches a single session to [cameraId] in place: the video input is
    /// swapped inside one begin/commitConfiguration, so the texture and
    /// session survive and the Flutter side never re-initializes. Frame
    /// analysis and streaming are stopped (their configuration is
    /// lens-specific). Fails with `unsupported` while recording and in dual
    /// mode, and with `CAMERA_NOT_FOUND` for an unknown id.
    func switchCamera(
        to cameraId: String,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Captures a still photo from the specified camera. [jpegQuality]
    /// (1-100) requests an explicit JPEG quality; nil keeps the
    /// platform-default settings.
    /// [flashMode] ('off'/'auto'/'always', nil = off) requests one-shot
    /// flash for this still only, independent of the torch.
    func takePicture(
        cameraId: String?,
        jpegQuality: Int64?,
        flashMode: String?,
        completion: @escaping (Result<String, Error>) -> Void
    )

    /// Starts automatic photo capture with the given Pigeon configuration.
    func startAutoCapture(config: ApiAutoCaptureConfig)

    /// Stops automatic photo capture.
    func stopAutoCapture()

    /// Starts frame analysis with the given configuration.
    func startFrameAnalysis(config: ApiFrameAnalysisConfig, flutterApi: DuetMediaFlutterApi)

    /// Hot-swaps the detection model on every analyzer this session runs
    /// without restarting analysis. `completion` resolves once the
    /// load has completed on the worker(s): failure when no analyzer is
    /// active (`no_analysis`) or when the load failed on any analyzer
    /// (`model_load_failed` - the previous model keeps running there).
    func setDetectionModel(
        modelPath: String,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Stops frame analysis.
    func stopFrameAnalysis()

    /// Suspends/resumes analysis without unloading the model.
    func setAnalysisSuspended(_ suspended: Bool)

    /// Starts (or replaces) JPEG frame streaming with the given configuration,
    /// independent of detection. Works without frame analysis being active.
    func startStreaming(config: ApiStreamConfig)

    /// Stops frame streaming (manual or detection-triggered).
    func stopStreaming()

    /// Turns the torch on/off on the camera selected by [cameraId] (nil =
    /// the session default: the back camera in dual mode, the active camera
    /// in single mode). Completes with `torch_unavailable` when the device
    /// has no torch. The state mutation runs on the session's queue; the
    /// completion may fire from that queue.
    func setTorch(
        enabled: Bool, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Sets the zoom factor (1.0 = no zoom), clamped to the device's
    /// available range, on the camera selected by [cameraId].
    /// Sets zoom, clamped to the camera's range. A positive
    /// [rampDurationMs] animates to the target via the native ramp; the
    /// result resolves when the ramp has started.
    func setZoom(
        zoom: Double, cameraId: String?, rampDurationMs: Int64?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Sets the focus point of interest from normalized upright-preview
    /// coordinates (0.0-1.0, x right, y down). Nil coordinates reset to
    /// continuous auto-focus at the sensor center. The preview->sensor
    /// coordinate transform is `sensorPointOfInterest`.
    func setFocusPoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Sets the auto-exposure metering point (same coordinate contract as
    /// `setFocusPoint`); nil coordinates reset to continuous auto-exposure.
    /// Sets the exposure-compensation offset in EV stops (clamped to the
    /// device's bias range); 0.0 resets.
    func setExposureOffset(
        offset: Double,
        cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Locks ("locked") or releases ("auto") focus at the current lens
    /// position.
    func setFocusMode(
        mode: String,
        cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Locks ("locked") or releases ("auto") auto-exposure at its
    /// current values.
    func setExposureMode(
        mode: String,
        cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    func setExposurePoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    )

    /// Updates the current display rotation (0/90/180/270 degrees), pushed by
    /// the plugin on every interface orientation change. Sessions read it at
    /// recording/stream start to compute the upright rotation for each
    /// camera. Thread-safe: called from the main thread, read from the
    /// camera/session queues.
    func setDisplayRotation(degrees: Int64)

    /// Releases all resources held by this session.
    ///
    /// NOTE: renamed from `release()` because `NSObject` inherits an Obj-C
    /// `release` selector (legacy manual retain/release). Declaring a
    /// protocol method named `release()` made Swift see two candidates
    /// and fail conformance with "candidate exactly matches" x2.
    func releaseSession()
}

#endif
