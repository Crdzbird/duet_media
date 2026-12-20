#if os(macOS)

@preconcurrency import FlutterMacOS
import AVFoundation
import Foundation

/// Central coordinator managing the camera session lifecycle and Flutter texture
/// registrations. Acts as the bridge between Pigeon host API calls and the
/// underlying `CameraSessionProtocol` implementation.
///
/// macOS supports single-camera sessions only: `AVCaptureMultiCamSession`
/// does not exist on the platform, so a dual-mode initialize fails cleanly.
final class CameraSessionCoordinator {

    // MARK: - Properties

    private nonisolated(unsafe) let textureRegistry: FlutterTextureRegistry
    private let flutterApi: DuetMediaFlutterApi

    private var activeSession: CameraSessionProtocol?

    /// Last known display rotation (always 0 on macOS - desktop windows do
    /// not rotate), replayed onto newly created sessions. Confined to the
    /// plugin's camera queue, where every coordinator call runs.
    private var displayRotationDegrees: Int64 = 0

    // Texture references for cleanup
    private var primaryTexture: FlutterCameraTexture?
    private var primaryTextureId: Int64?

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
    /// Returns an `ApiTextureIds` with the primary texture ID. Dual mode is
    /// unsupported on macOS and fails with `unsupported`.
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
                hasSound: hasSound
            )
        case .dual:
            throw PigeonError(
                code: "unsupported",
                message: "Dual-camera capture is not supported on macOS",
                details: nil
            )
        }
        // Replay the current display rotation so the new session computes
        // recording transforms / stream rotations correctly from the start.
        activeSession?.setDisplayRotation(degrees: displayRotationDegrees)
        return ids
    }

    /// Stores and forwards the display rotation. Must run on the camera
    /// queue, like every other coordinator call.
    func setDisplayRotation(degrees: Int64) {
        displayRotationDegrees = degrees
        activeSession?.setDisplayRotation(degrees: degrees)
    }

    func startPreview() {
        activeSession?.startPreview()
    }

    func startRecording(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?
    ) {
        activeSession?.startRecording(
            outputDirectory: outputDirectory,
            videoBitrate: videoBitrate,
            maxDurationMs: maxDurationMs,
            audioEnabled: audioEnabled
        )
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
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.takePicture(
            cameraId: cameraId, jpegQuality: jpegQuality, completion: completion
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
        zoom: Double, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let session = activeSession else {
            completion(.failure(Self.noActiveSessionError()))
            return
        }
        session.setZoom(
            zoom: zoom, cameraId: cameraId, completion: completion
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

    /// Suspends/resumes analysis without unloading the model.
    func perfStats() -> [ApiCameraPerfStats] {
        activeSession?.perfStats() ?? []
    }

    func setAnalysisSuspended(_ suspended: Bool) {
        activeSession?.setAnalysisSuspended(suspended)
    }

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
        onMainSync {
            if let id = primaryId {
                textureRegistry.unregisterTexture(id)
            }
        }

        primaryTexture = nil
        primaryTextureId = nil
    }

    private func initializeSingleCamera(
        cameraId: String, width: Int, height: Int, hasSound: Bool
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
            hasSound: hasSound
        )
        activeSession = session

        return ApiTextureIds(
            primary: textureId,
            primaryWidth: Int64(width),
            primaryHeight: Int64(height)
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
