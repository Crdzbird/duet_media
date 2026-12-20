#if os(iOS)

@preconcurrency import Flutter
import AVFoundation
import CoreLocation
import Photos
import UIKit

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
        instance.textureRegistry = registrar.textures()

        let messenger = registrar.messenger()
        let flutterApi = DuetMediaFlutterApi(
            binaryMessenger: messenger,
            messageChannelSuffix: "darwin"
        )
        instance.flutterApi = flutterApi

        instance.coordinator = CameraSessionCoordinator(
            textureRegistry: registrar.textures(),
            flutterApi: flutterApi
        )

        DuetMediaHostApiSetup.setUp(
            binaryMessenger: messenger,
            api: instance,
            messageChannelSuffix: "darwin"
        )

        instance.observeInterfaceOrientation()
        instance.observeAppBackgrounding()
        registrar.publish(instance)
    }

    /// Closes the camera when its Flutter engine goes away, for example in an
    /// app that shows Flutter in one screen and did not dispose the controller.
    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
        NotificationCenter.default.removeObserver(self)
        guard let coordinator else { return }
        self.coordinator = nil
        cameraQueue.async { coordinator.dispose() }
    }

    /// Finalizes an in-flight recording when the app backgrounds.
    ///
    /// iOS has no equivalent of Android's camera foreground service:
    /// AVFoundation suspends capture on backgrounding, and a writer left
    /// open across that suspension produces an unplayable file. Closing it
    /// here trades a shorter clip for a valid one. Runs on the camera
    /// queue, like every other coordinator call.
    private func observeAppBackgrounding() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, let coordinator = self.coordinator else {
                return
            }
            self.finishInBackground { done in
                self.cameraQueue.async {
                    coordinator.finalizeRecordingForBackground(completion: done)
                }
            }
        }
    }

    /// Runs [work] with extra time from iOS, which otherwise suspends the app
    /// moments after it left the foreground, possibly before the file is
    /// closed. [work] calls its argument when it is done.
    private func finishInBackground(_ work: (@escaping () -> Void) -> Void) {
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask(
            withName: "duet_media.finishRecording", expirationHandler: end
        )
        work { DispatchQueue.main.async(execute: end) }
    }

    // MARK: - Display rotation reporting

    private var lastRotationDegrees: Int64 = -1

    /// Reports the interface rotation (0/90/180/270) to Dart on every
    /// orientation change (and once at startup) so previews can stay upright
    /// across device rotation. Matches the Android display-rotation semantic.
    private func observeInterfaceOrientation() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(deviceOrientationDidChange),
            name: UIDevice.orientationDidChangeNotification,
            object: nil
        )
        DispatchQueue.main.async { [weak self] in self?.emitInterfaceRotation() }
    }

    @objc private func deviceOrientationDidChange() {
        emitInterfaceRotation()
    }

    /// Runs on the main thread (notifications + startup dispatch).
    private func emitInterfaceRotation() {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }.first
        guard let orientation = scene?.interfaceOrientation else { return }
        let degrees: Int64
        switch orientation {
        case .portrait: degrees = 0
        case .landscapeRight: degrees = 90
        case .portraitUpsideDown: degrees = 180
        case .landscapeLeft: degrees = 270
        default: return
        }
        guard degrees != lastRotationDegrees else { return }
        lastRotationDegrees = degrees
        // Keep the native sessions in sync too: they read the rotation at
        // recording/stream start to compute upright transforms. Hop to the
        // camera queue, where all coordinator state is confined.
        if let coordinator = coordinator {
            cameraQueue.async { coordinator.setDisplayRotation(degrees: degrees) }
        }
        flutterApi?.onDeviceOrientationChanged(
            displayRotationDegrees: degrees
        ) { _ in }
    }

    // MARK: - DuetMediaHostApi (synchronous - lightweight, safe on main)

    func getPlatformName() throws -> String {
        return "iOS"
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
    // failures that surface later inside the analyzer - e.g. a TFLite model
    // that fails to load - are reported through the event channel as
    // `model_load_failed` error events, not through this completion.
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
        // Add-only access: the narrowest photo-library scope (requires
        // NSPhotoLibraryAddUsageDescription in the host app).
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async {
                    completion(.failure(PigeonError(
                        code: "permission_denied",
                        message: "Photo library add access denied",
                        details: nil
                    )))
                }
                return
            }
            let url = URL(fileURLWithPath: filePath)
            let isVideo = url.pathExtension.lowercased() == "mp4"
            var placeholder: PHObjectPlaceholder?
            PHPhotoLibrary.shared().performChanges({
                let request = isVideo
                    ? PHAssetChangeRequest.creationRequestForAssetFromVideo(
                        atFileURL: url)
                    : PHAssetChangeRequest.creationRequestForAssetFromImage(
                        atFileURL: url)
                // PhotoKit-level location covers photos AND videos -
                // richer than EXIF-only enrichment.
                if let lat = latitude, let lng = longitude {
                    request?.location = CLLocation(
                        latitude: lat, longitude: lng)
                }
                placeholder = request?.placeholderForCreatedAsset
                // Album grouping: create-or-reuse needs a fetch +
                // conditional create; kept minimal - the album parameter
                // shapes Android's folder layout, and iOS assets land in
                // the library root (Recents).
                _ = album
            }) { success, error in
                DispatchQueue.main.async {
                    if success, let id = placeholder?.localIdentifier {
                        completion(.success(id))
                    } else {
                        completion(.failure(PigeonError(
                            code: "gallery_save_failed",
                            message: error?.localizedDescription
                                ?? "Failed to save to photo library",
                            details: nil
                        )))
                    }
                }
            }
        }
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
        // terminated session. The host app must declare NSCameraUsageDescription.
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
        // Lock-free snapshots; safe to read from the platform thread.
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
        // The engine only matters on Android. AVAssetWriter already provides
        // per-frame control, so both values behave identically here.
        // Composite recording is Android-only until the Metal compositor
        // lands (gated on physical-device validation with the iOS batch).
        guard composite == nil else {
            completion(.failure(PigeonError(
                code: "unsupported",
                message: "Composite recording is not yet supported on iOS",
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
                    audioEnabled: false,
                    videoCodec: videoCodec,
                    timelapseSpeed: timelapseSpeed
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
                    audioEnabled: audioEnabled,
                    videoCodec: videoCodec,
                    timelapseSpeed: timelapseSpeed
                )
            }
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
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            coordinator.takePicture(
                cameraId: cameraId, jpegQuality: jpegQuality,
                flashMode: flashMode
            ) { result in
                DispatchQueue.main.async { completion(result.coded("PHOTO_CAPTURE_FAILED")) }
            }
        }
    }

    // MARK: - DuetMediaHostApi (camera controls)

    // Control calls hop to cameraQueue (serialized with every other host
    // call), then into the session's own queue where the device mutation
    // happens; the session's completion is posted back to the main thread -
    // the same delivery pattern as takePicture.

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
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            coordinator.setExposureOffset(
                offset: offset, cameraId: cameraId
            ) { result in
                DispatchQueue.main.async { completion(result.coded("operation_error")) }
            }
        }
    }

    func setFocusMode(
        mode: String,
        cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            coordinator.setFocusMode(mode: mode, cameraId: cameraId) { result in
                DispatchQueue.main.async { completion(result.coded("operation_error")) }
            }
        }
    }

    func setExposureMode(
        mode: String,
        cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let coordinator = coordinator else {
            completion(.failure(pigeonNotInitialized()))
            return
        }
        cameraQueue.async {
            coordinator.setExposureMode(mode: mode, cameraId: cameraId) { result in
                DispatchQueue.main.async { completion(result.coded("operation_error")) }
            }
        }
    }

    func setZoom(
        zoom: Double, cameraId: String?, rampDurationMs: Int64?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        runCameraControl(completion: completion) { coordinator, done in
            coordinator.setZoom(
                zoom: zoom, cameraId: cameraId,
                rampDurationMs: rampDurationMs, completion: done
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
