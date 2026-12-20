#if os(macOS)

@preconcurrency import FlutterMacOS
import AVFoundation

public class DuetMediaPlugin: NSObject, FlutterPlugin, DuetMediaHostApi {

    private var coordinator: CameraSessionCoordinator?

    /// Whether the app opened the camera with sound. Main thread only.
    private var hasSound = true
    private var flutterApi: DuetMediaFlutterApi?
    private var textureRegistry: FlutterTextureRegistry?

    /// Serial queue for camera operations to keep them off the main thread.
    private let cameraQueue = DispatchQueue(
        label: "com.duetMedia.plugin.camera",
        qos: .userInitiated
    )

    // MARK: - FlutterPlugin

    public static func register(with registrar: FlutterPluginRegistrar) {
        DetectionRuntime.connect()
        let instance = DuetMediaPlugin()
        instance.textureRegistry = registrar.textures

        let messenger = registrar.messenger
        let flutterApi = DuetMediaFlutterApi(
            binaryMessenger: messenger,
            messageChannelSuffix: "darwin"
        )
        instance.flutterApi = flutterApi

        instance.coordinator = CameraSessionCoordinator(
            textureRegistry: registrar.textures,
            flutterApi: flutterApi
        )

        DuetMediaHostApiSetup.setUp(
            binaryMessenger: messenger,
            api: instance,
            messageChannelSuffix: "darwin"
        )

        // Desktop windows do not rotate: emit the one-and-only display
        // rotation (0 degrees) once at startup so Dart-side rotation math
        // has a defined value, matching the mobile startup emission.
        DispatchQueue.main.async {
            flutterApi.onDeviceOrientationChanged(
                displayRotationDegrees: 0
            ) { _ in }
        }
    }

    // MARK: - DuetMediaHostApi (synchronous - lightweight, safe on main)

    func getPlatformName() throws -> String {
        return "macOS"
    }

    func queryDeviceCapabilities(
        completion: @escaping (Result<ApiDeviceCapabilities, Error>) -> Void
    ) {
        // Device discovery runs off the platform thread so a query during
        // preview never drops frames; the reply hops back to main (Pigeon
        // channel replies are platform-thread-only).
        DispatchQueue.global(qos: .userInitiated).async {
            let capabilities = DeviceCapabilityInspector.queryCapabilities()
            DispatchQueue.main.async {
                completion(.success(capabilities))
            }
        }
    }

    // These mutate session state (timers, analyzer, config). Confine that
    // mutation to cameraQueue - the same queue as initialize/start/stop - so
    // it does not race those operations from the main thread. The nil-check
    // stays synchronous so the `throws` contract is preserved.
    func startAutoCapture(config: ApiAutoCaptureConfig) throws {
        guard let coordinator = coordinator else {
            throw pigeonNotInitialized()
        }
        cameraQueue.async { coordinator.startAutoCapture(config: config) }
    }

    func stopAutoCapture() throws {
        guard let coordinator = coordinator else {
            throw pigeonNotInitialized()
        }
        cameraQueue.async { coordinator.stopAutoCapture() }
    }

    // Analysis/streaming lifecycle. The state mutation stays confined to
    // cameraQueue - the same queue as initialize/start/stop - and the
    // completion fires on the main thread once that mutation has run (the
    // same delivery as every other async host method below, via
    // runInBackground). The completion only acknowledges the dispatch:
    // failures that surface later inside the analyzer, such as a model path in
    // an app without the detection runtime, are sent as `model_load_failed`
    // error events instead.
    func startFrameAnalysis(
        config: ApiFrameAnalysisConfig,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.startFrameAnalysis(config: config)
        }
    }

    func saveToGallery(
        filePath: String,
        album: String?,
        latitude: Double?,
        longitude: Double?,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        completion(.failure(PigeonError(
            code: "unsupported",
            message: "Gallery save is not supported on macOS",
            details: nil
        )))
    }

    func setDetectionModel(
        modelPath: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        // Resolves only once the swap has landed on the analyzer worker(s),
        // so callers can await the new model being live.
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            coordinator.setDetectionModel(modelPath: modelPath) { result in
                DispatchQueue.main.async { completion(result.coded("operation_error")) }
            }
        }
    }

    func stopFrameAnalysis(
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.stopFrameAnalysis()
        }
    }

    func setAnalysisSuspended(
        suspended: Bool,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.setAnalysisSuspended(suspended)
        }
    }

    func startStreaming(
        config: ApiStreamConfig,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.startStreaming(config: config)
        }
    }

    func stopStreaming(
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.stopStreaming()
        }
    }

    // MARK: - DuetMediaHostApi (async - dispatched to background queue)

    func initialize(
        mode: ApiCameraMode,
        primaryResolution: ApiResolutionConfig?,
        secondaryResolution: ApiResolutionConfig?,
        // previewEnabled is an Android knob: this
        // platform feeds preview and analysis from ONE video output, so
        // there is no separate preview stream to switch off.
        previewEnabled: Bool?,
        audioEnabled: Bool?,
        completion: @escaping (Result<ApiTextureIds, Error>) -> Void
    ) {
        // Surface a typed permission error instead of a silently black or
        // terminated session. The host app must declare NSCameraUsageDescription
        // (and the camera entitlement when sandboxed).
        ensureAuthorized(for: .video) { [weak self] granted in
            guard let self = self else { return }
            guard granted else {
                DispatchQueue.main.async {
                    completion(.failure(
                        self.permissionDenied("Camera permission denied")
                    ))
                }
                return
            }
            let hasSound = audioEnabled ?? true
            DispatchQueue.main.async { self.hasSound = hasSound }
            self.runInBackground(completion: completion) { coordinator in
                try coordinator.initialize(
                    mode: mode,
                    primaryResolution: primaryResolution,
                    secondaryResolution: secondaryResolution,
                    hasSound: hasSound
                )
            }
        }
    }

    func startPreview(
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.startPreview()
        }
    }

    func getPerfStats(
        completion: @escaping (Result<[ApiCameraPerfStats], Error>) -> Void
    ) {
        completion(.success(coordinator?.perfStats() ?? []))
    }

    func switchCamera(
        cameraId: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            coordinator.switchCamera(to: cameraId) { result in
                // The session resolves on its sessionQueue; Pigeon channel
                // replies are platform-thread-only.
                DispatchQueue.main.async { completion(result.coded("operation_error")) }
            }
        }
    }

    func startRecording(
        outputDirectory: String?,
        videoBitrate: Int64?,
        maxDurationMs: Int64?,
        audioEnabled: Bool?,
        videoCodec: String?,
        engine: String?,
        timelapseSpeed: Double?,
        composite: ApiCompositeConfig?,
        background: ApiBackgroundRecordingConfig?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        // `background` is Android's foreground-service knob; a macOS app
        // is not denied the camera when it loses focus, so recording
        // already continues and there is nothing to arrange.
        guard composite == nil else {
            completion(.failure(PigeonError(
                code: "unsupported",
                message: "Composite recording is not supported on macOS",
                details: nil
            )))
            return
        }
        // Video-only recording ([audioEnabled] false) never touches the
        // microphone, so the audio permission flow (and its prompt) is
        // skipped entirely.
        guard audioEnabled ?? true, hasSound else {
            runInBackground(completion: completion) { coordinator in
                coordinator.startRecording(
                    outputDirectory: outputDirectory,
                    videoBitrate: videoBitrate,
                    maxDurationMs: maxDurationMs,
                    audioEnabled: false
                )
            }
            return
        }
        // Recording captures audio; require microphone authorization. The host
        // app must declare NSMicrophoneUsageDescription.
        ensureAuthorized(for: .audio) { [weak self] granted in
            guard let self = self else { return }
            guard granted else {
                DispatchQueue.main.async {
                    completion(.failure(
                        self.permissionDenied("Microphone permission denied")
                    ))
                }
                return
            }
            self.runInBackground(completion: completion) { coordinator in
                coordinator.startRecording(
                    outputDirectory: outputDirectory,
                    videoBitrate: videoBitrate,
                    maxDurationMs: maxDurationMs,
                    audioEnabled: audioEnabled
                )
            }
        }
    }

    func pauseRecording(
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.pauseRecording()
        }
    }

    func resumeRecording(
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.resumeRecording()
        }
    }

    func stopRecording(
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.stopRecording()
        }
    }

    func stopPreview(
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.stopPreview()
        }
    }

    func disposeCamera(
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runInBackground(completion: completion) { coordinator in
            coordinator.dispose()
        }
    }

    func takePicture(
        cameraId: String?,
        jpegQuality: Int64?,
        flashMode: String?,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        // flashMode is dropped: Mac cameras have no flash unit.
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            coordinator.takePicture(
                cameraId: cameraId, jpegQuality: jpegQuality
            ) { result in
                DispatchQueue.main.async { completion(result.coded("PHOTO_CAPTURE_FAILED")) }
            }
        }
    }

    // MARK: - DuetMediaHostApi (camera controls)

    // Control calls hop to cameraQueue (serialized with every other host
    // call), then into the session's own queue, which resolves them with the
    // platform's unsupported-control errors; the session's completion is
    // posted back to the main thread - the same delivery pattern as
    // takePicture.

    func setTorch(
        enabled: Bool, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runCameraControl(completion: completion) { coordinator, done in
            coordinator.setTorch(
                enabled: enabled, cameraId: cameraId, completion: done
            )
        }
    }

    func setExposureOffset(
        offset: Double,
        cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        // Mac cameras expose no exposure-bias control through this plugin.
        completion(.failure(PigeonError(
            code: "unsupported",
            message: "Exposure compensation is not supported on macOS",
            details: nil
        )))
    }

    func setFocusMode(
        mode: String,
        cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        completion(.failure(PigeonError(
            code: "unsupported",
            message: "Focus lock is not supported on macOS",
            details: nil
        )))
    }

    func setExposureMode(
        mode: String,
        cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        completion(.failure(PigeonError(
            code: "unsupported",
            message: "Exposure lock is not supported on macOS",
            details: nil
        )))
    }

    func setZoom(
        zoom: Double, cameraId: String?,
        rampDurationMs: Int64?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runCameraControl(completion: completion) { coordinator, done in
            coordinator.setZoom(
                zoom: zoom, cameraId: cameraId, completion: done
            )
        }
    }

    func setFocusPoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runCameraControl(completion: completion) { coordinator, done in
            coordinator.setFocusPoint(
                x: x, y: y, cameraId: cameraId, completion: done
            )
        }
    }

    func setExposurePoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runCameraControl(completion: completion) { coordinator, done in
            coordinator.setExposurePoint(
                x: x, y: y, cameraId: cameraId, completion: done
            )
        }
    }

    // MARK: - Helpers

    /// Dispatches a completion-carrying camera-control call to the camera
    /// queue and posts the session's result back to the main thread.
    private func runCameraControl(
        completion: @escaping (Result<Void, Error>) -> Void,
        block: @escaping (
            CameraSessionCoordinator,
            @escaping (Result<Void, Error>) -> Void
        ) -> Void
    ) {
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            block(coordinator) { result in
                DispatchQueue.main.async { completion(result.coded("operation_error")) }
            }
        }
    }

    /// Dispatches [block] to the camera queue and posts the result back
    /// to the main thread via [completion].
    private func runInBackground<T>(
        completion: @escaping (Result<T, Error>) -> Void,
        block: @escaping (CameraSessionCoordinator) throws -> T
    ) {
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            do {
                let result = try block(coordinator)
                DispatchQueue.main.async { completion(.success(result)) }
            } catch {
                let failure = Result<T, Error>.failure(error).coded("operation_error")
                DispatchQueue.main.async { completion(failure) }
            }
        }
    }

    private func pigeonNotInitialized() -> PigeonError {
        PigeonError(
            code: "NOT_INITIALIZED",
            message: "Plugin not initialized",
            details: nil
        )
    }

    private func permissionDenied(_ message: String) -> PigeonError {
        PigeonError(code: "permission_denied", message: message, details: nil)
    }

    /// Checks (and requests, if undetermined) authorization for [mediaType],
    /// invoking [completion] with whether access is granted. The callback may
    /// run on an arbitrary queue.
    private func ensureAuthorized(
        for mediaType: AVMediaType,
        completion: @escaping (Bool) -> Void
    ) {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: mediaType) { granted in
                completion(granted)
            }
        case .denied, .restricted:
            completion(false)
        @unknown default:
            completion(false)
        }
    }
}

#endif
