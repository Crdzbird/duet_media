#if os(iOS)

@preconcurrency import Flutter
import AVFoundation
import Foundation

/// Central coordinator managing the camera session lifecycle and Flutter texture
/// registrations. Acts as the bridge between Pigeon host API calls and the
/// underlying `CameraSessionProtocol` implementation.
final class CameraSessionCoordinator {

    // MARK: - Properties

    private nonisolated(unsafe) let textureRegistry: FlutterTextureRegistry
    private let flutterApi: DuetMediaFlutterApi

    private var activeSession: CameraSessionProtocol?

    /// Last known display rotation (0/90/180/270 degrees), replayed onto
    /// newly created sessions. Confined to the plugin's camera queue, where
    /// every coordinator call runs.
    private var displayRotationDegrees: Int64 = 0

    // Texture references for cleanup
    private var primaryTexture: FlutterCameraTexture?
    private var secondaryTexture: FlutterCameraTexture?
    private var primaryTextureId: Int64?
    private var secondaryTextureId: Int64?

    // MARK: - Init

    init(textureRegistry: FlutterTextureRegistry, flutterApi: DuetMediaFlutterApi) {
        self.textureRegistry = textureRegistry
        self.flutterApi = flutterApi
    }

    // MARK: - Public API

    /// Queries the device's camera capabilities.
    func queryDeviceCapabilities() -> ApiDeviceCapabilities {
        return DeviceCapabilityInspector.queryCapabilities()
    }

    /// Initializes the camera session based on the given Pigeon mode and resolution configs.
    ///
    /// Returns an `ApiTextureIds` with primary (and optionally secondary) texture IDs.
    func initialize(
        mode: ApiCameraMode,
        primaryResolution: ApiResolutionConfig?,
        secondaryResolution: ApiResolutionConfig?,
        hasSound: Bool
    ) throws -> ApiTextureIds {
        // Dispose any existing session first
        disposeInternal()

        let resolution = resolveResolution(primaryResolution)

        let ids: ApiTextureIds
        switch mode.type {
        case .single:
            ids = try initializeSingleCamera(
                cameraId: mode.cameraId ?? "back_camera",
                width: resolution.width,
                height: resolution.height,
                fps: primaryResolution.map { Int($0.fps) },
                stabilization: primaryResolution?.stabilization,
                hasSound: hasSound
            )
        case .dual:
            let dualRes = resolveResolution(secondaryResolution, defaultPreset: .hd720)
            ids = try initializeDualCamera(
                frontCameraId: mode.frontCameraId ?? "front_camera",
                backCameraId: mode.backCameraId ?? "back_camera",
                width: resolution.width,
                height: resolution.height,
                secondaryWidth: dualRes.width,
                secondaryHeight: dualRes.height,
                stabilization: primaryResolution?.stabilization,
                hasSound: hasSound
            )
        }
        // Replay the current display rotation so the new session computes
        // recording transforms / stream rotations correctly from the start.
        activeSession?.setDisplayRotation(degrees: displayRotationDegrees)
        return ids
    }

    /// Stores and forwards the display rotation pushed by the plugin on
    /// every interface orientation change. Must run on the camera queue,
    /// like every other coordinator call.
    func setDisplayRotation(degrees: Int64) {
        displayRotationDegrees = degrees
        activeSession?.setDisplayRotation(degrees: degrees)
    }

    func startPreview() {
        activeSession?.startPreview()
    }

    func startRecording(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?, videoCodec: String?, timelapseSpeed: Double?
    ) {
        activeSession?.startRecording(
            outputDirectory: outputDirectory,
            videoBitrate: videoBitrate,
            maxDurationMs: maxDurationMs,
            audioEnabled: audioEnabled,
            videoCodec: videoCodec,
            timelapseSpeed: timelapseSpeed
        )
    }

    /// Finalizes a recording because the app is backgrounding (iOS only).
    ///
    /// AVFoundation suspends capture when an app leaves the foreground and
    /// offers no exemption for camera capture - Android's foreground
    /// service has no counterpart here. A writer left open across the
    /// suspension yields a file with no moov atom, i.e. an unplayable
    /// clip, so the recording is closed while it is still valid. The usual
    /// `videoFileReady` follows; the info event explains why it stopped.
    ///
    /// The session knows whether a recording runs, also one that a detection
    /// started or that already stopped by itself. [completion] runs when the
    /// files are finished, or at once when nothing was recording.
    func finalizeRecordingForBackground(completion: @escaping () -> Void) {
        guard let session = activeSession else {
            completion()
            return
        }
        let api = flutterApi
        session.finishRecording { wasRecording in
            defer { completion() }
            guard wasRecording else { return }
            let event = ApiCaptureEvent(
                type: "info",
                message: "Recording finalized because the app entered the "
                    + "background: iOS suspends camera capture and cannot "
                    + "continue recording.",
                code: "recording_finalized_in_background"
            )
            DispatchQueue.main.async { api.onCaptureEvent(event: event) { _ in } }
        }
    }

    /// Suspends/resumes analysis without unloading the model.
    func setAnalysisSuspended(_ suspended: Bool) {
        activeSession?.setAnalysisSuspended(suspended)
    }

    func pauseRecording() {
        activeSession?.pauseRecording()
    }

    func resumeRecording() {
        activeSession?.resumeRecording()
    }

    func stopRecording() {
        activeSession?.stopRecording()
    }

    func stopPreview() {
        activeSession?.stopPreview()
    }

    func perfStats() -> [ApiCameraPerfStats] {
        activeSession?.perfStats() ?? []
    }

    func switchCamera(
        to cameraId: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(PigeonError(
                code: "no_camera", message: "No active camera session",
                details: nil)))
            return
        }
        session.switchCamera(to: cameraId, completion: completion)
    }

    func takePicture(
        cameraId: String?,
        jpegQuality: Int64?,
        flashMode: String?,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.takePicture(
            cameraId: cameraId,
            jpegQuality: jpegQuality,
            flashMode: flashMode,
            completion: completion
        )
    }

    // MARK: - Camera Controls

    func setTorch(
        enabled: Bool, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.setTorch(
            enabled: enabled, cameraId: cameraId, completion: completion
        )
    }

    func setZoom(
        zoom: Double, cameraId: String?, rampDurationMs: Int64?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.setZoom(
            zoom: zoom, cameraId: cameraId, rampDurationMs: rampDurationMs,
            completion: completion
        )
    }

    func setExposureOffset(
        offset: Double, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.setExposureOffset(
            offset: offset, cameraId: cameraId, completion: completion
        )
    }

    func setFocusMode(
        mode: String, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.setFocusMode(
            mode: mode, cameraId: cameraId, completion: completion
        )
    }

    func setExposureMode(
        mode: String, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.setExposureMode(
            mode: mode, cameraId: cameraId, completion: completion
        )
    }

    func setFocusPoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.setFocusPoint(
            x: x, y: y, cameraId: cameraId, completion: completion
        )
    }

    func setExposurePoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.setExposurePoint(
            x: x, y: y, cameraId: cameraId, completion: completion
        )
    }

    private static func noActiveSessionError() -> PigeonError {
        PigeonError(code: "no_camera", message: "No active session", details: nil)
    }

    func startAutoCapture(config: ApiAutoCaptureConfig) {
        activeSession?.startAutoCapture(config: config)
    }

    func stopAutoCapture() {
        activeSession?.stopAutoCapture()
    }

    func startFrameAnalysis(config: ApiFrameAnalysisConfig) {
        activeSession?.startFrameAnalysis(config: config, flutterApi: flutterApi)
    }

    func stopFrameAnalysis() {
        activeSession?.stopFrameAnalysis()
    }

    /// Hot-swaps the detection model on the active session's analyzers.
    /// A swap with no session is an error the caller wants to
    /// know about, not a silent no-op.
    func setDetectionModel(
        modelPath: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(PigeonError(
                code: "no_analysis",
                message: "setDetectionModel requires an initialized session "
                    + "with active frame analysis",
                details: nil
            )))
            return
        }
        session.setDetectionModel(
            modelPath: modelPath, completion: completion
        )
    }

    func startStreaming(config: ApiStreamConfig) {
        activeSession?.startStreaming(config: config)
    }

    func stopStreaming() {
        activeSession?.stopStreaming()
    }

    func dispose() {
        disposeInternal()
    }

    // MARK: - Private

    /// Runs `body` on the main thread, synchronously. The engine's texture
    /// registry is a platform-thread API (register/unregister off main risks
    /// embedder assertions); coordinator calls arrive on the plugin's
    /// cameraQueue, which never blocks on main, so a main.sync hop here
    /// cannot deadlock.
    private func onMainSync<T>(_ body: () -> T) -> T {
        if Thread.isMainThread { return body() }
        return DispatchQueue.main.sync(execute: body)
    }

    private func disposeInternal() {
        activeSession?.releaseSession()
        activeSession = nil

        let primaryId = primaryTextureId
        let secondaryId = secondaryTextureId
        onMainSync {
            if let id = primaryId {
                textureRegistry.unregisterTexture(id)
            }
            if let id = secondaryId {
                textureRegistry.unregisterTexture(id)
            }
        }

        primaryTexture = nil
        secondaryTexture = nil
        primaryTextureId = nil
        secondaryTextureId = nil
    }

    private func initializeSingleCamera(
        cameraId: String, width: Int, height: Int,
        fps: Int?, stabilization: String?, hasSound: Bool
    ) throws -> ApiTextureIds {
        let texture = FlutterCameraTexture()
        let textureId = onMainSync { textureRegistry.register(texture) }

        primaryTexture = texture
        primaryTextureId = textureId

        let session = SingleCameraSession(
            cameraId: cameraId,
            cameraTexture: texture,
            textureId: textureId,
            textureRegistry: textureRegistry,
            flutterApi: flutterApi,
            width: width,
            height: height,
            targetFps: fps,
            stabilization: stabilization,
            hasSound: hasSound
        )
        activeSession = session

        return ApiTextureIds(
            primary: textureId,
            primaryOrientation: iosSensorOrientationDegrees,
            primaryWidth: Int64(width),
            primaryHeight: Int64(height)
        )
    }

    private func initializeDualCamera(
        frontCameraId: String,
        backCameraId: String,
        width: Int,
        height: Int,
        secondaryWidth: Int,
        secondaryHeight: Int,
        stabilization: String?,
        hasSound: Bool
    ) throws -> ApiTextureIds {
        guard AVCaptureMultiCamSession.isMultiCamSupported else {
            throw PigeonError(
                code: "MULTI_CAM_NOT_SUPPORTED",
                message: "Multi-cam not supported on this device",
                details: nil
            )
        }

        let backTex = FlutterCameraTexture()
        let frontTex = FlutterCameraTexture()
        let (backTexId, frontTexId) = onMainSync {
            (textureRegistry.register(backTex), textureRegistry.register(frontTex))
        }

        primaryTexture = backTex
        primaryTextureId = backTexId
        secondaryTexture = frontTex
        secondaryTextureId = frontTexId

        let session = DualCameraSession(
            frontCameraId: frontCameraId,
            backCameraId: backCameraId,
            frontTexture: frontTex,
            backTexture: backTex,
            frontTextureId: frontTexId,
            backTextureId: backTexId,
            textureRegistry: textureRegistry,
            flutterApi: flutterApi,
            width: width,
            height: height,
            stabilization: stabilization,
            hasSound: hasSound
        )
        activeSession = session

        return ApiTextureIds(
            primary: backTexId,
            secondary: frontTexId,
            primaryOrientation: iosSensorOrientationDegrees,
            secondaryOrientation: iosSensorOrientationDegrees,
            primaryWidth: Int64(width),
            primaryHeight: Int64(height),
            secondaryWidth: Int64(secondaryWidth),
            secondaryHeight: Int64(secondaryHeight)
        )
    }

    private func resolveResolution(
        _ config: ApiResolutionConfig?,
        defaultPreset: ApiResolutionPreset = .fhd1080
    ) -> (width: Int, height: Int) {
        let preset = config?.preset ?? defaultPreset

        switch preset {
        case .uhd2160:
            return (3840, 2160)
        case .fhd1080:
            return (1920, 1080)
        case .hd720:
            return (1280, 720)
        case .sd480:
            return (640, 480)
        }
    }
}

#endif
