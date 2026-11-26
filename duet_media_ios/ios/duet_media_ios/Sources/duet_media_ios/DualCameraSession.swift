@preconcurrency import Flutter
import AVFoundation
import Foundation

/// A dual-camera capture session using `AVCaptureMultiCamSession` for
/// simultaneous front and back camera capture.
final class DualCameraSession: NSObject, CameraSessionProtocol {

    // MARK: - Properties

    private let multiCamSession = AVCaptureMultiCamSession()

    private let frontVideoOutput = AVCaptureVideoDataOutput()
    private let backVideoOutput = AVCaptureVideoDataOutput()
    private let audioDataOutput = AVCaptureAudioDataOutput()
    private let frontPhotoOutput = AVCapturePhotoOutput()
    private let backPhotoOutput = AVCapturePhotoOutput()

    /// Dedicated serial queue for ALL multi-cam session configuration and
    /// start/stop, keeping session mutation off the main and capture queues.
    private let sessionQueue = DispatchQueue(label: "com.duetMedia.dualCamera.session")
    private let frontVideoQueue = DispatchQueue(label: "com.duetMedia.dualCamera.frontVideo")
    private let backVideoQueue = DispatchQueue(label: "com.duetMedia.dualCamera.backVideo")
    private let audioQueue = DispatchQueue(label: "com.duetMedia.dualCamera.audio")

    private let frontTexture: FlutterCameraTexture
    private let backTexture: FlutterCameraTexture
    private let frontTextureId: Int64
    private let backTextureId: Int64
    private nonisolated(unsafe) let textureRegistry: FlutterTextureRegistry
    private let flutterApi: DuetMediaFlutterApi

    private let frontCameraId: String
    private let backCameraId: String

    // Devices and explicit connections owned by the no-connections multicam
    // wiring (see `configureCamera`). Kept so format downgrades, system
    // pressure handling and mirroring can address them after configuration.
    private var frontDevice: AVCaptureDevice?
    private var backDevice: AVCaptureDevice?
    private var frontVideoConnection: AVCaptureConnection?
    private var backVideoConnection: AVCaptureConnection?

    /// KVO tokens for `AVCaptureDevice.systemPressureState` on both cameras.
    /// Invalidated in `releaseSession`.
    private var systemPressureObservations: [NSKeyValueObservation] = []

    /// Whether preview is meant to be running, confined to sessionQueue.
    /// Drives the automatic restart after an interruption ends or media
    /// services reset (see the session notification handlers).
    private var previewIntended = false

    /// Current display rotation in degrees, pushed by the plugin on every
    /// interface orientation change (main thread) and read at recording and
    /// stream start from the camera/session queues — hence the lock. A plain
    /// sessionQueue confinement would deadlock: detection-triggered
    /// recordings call startRecording from sessionQueue itself.
    private let displayRotationLock = NSLock()
    private var _displayRotationDegrees: Int64 = 0
    private var displayRotationDegrees: Int64 {
        displayRotationLock.lock()
        defer { displayRotationLock.unlock() }
        return _displayRotationDegrees
    }

    func setDisplayRotation(degrees: Int64) {
        displayRotationLock.lock()
        _displayRotationDegrees = degrees
        displayRotationLock.unlock()
    }

    /// Guards every field `captureOutput` reads per frame on the video/audio
    /// capture queues while `sessionQueue` mutates it: the recording flag and
    /// writers, the frame analyzers, the frame streamers, and the
    /// frame-interval auto-capture counters. Without it a reference swap on
    /// sessionQueue races the capture-queue read — a torn ARC load can
    /// over-release and crash. Held only for pointer-sized loads/stores,
    /// never across calls into the guarded objects.
    private let captureStateLock = NSLock()

    private func withCaptureState<T>(_ body: () -> T) -> T {
        captureStateLock.lock()
        defer { captureStateLock.unlock() }
        return body()
    }

    // Recording state: written on sessionQueue, read per-frame in
    // `captureOutput` — all access goes through the capture-state lock.
    private var _frontMediaWriter: MediaFileWriter?
    private var _backMediaWriter: MediaFileWriter?
    private var _isRecording = false
    private var frontMediaWriter: MediaFileWriter? {
        get { withCaptureState { _frontMediaWriter } }
        set { withCaptureState { _frontMediaWriter = newValue } }
    }
    private var backMediaWriter: MediaFileWriter? {
        get { withCaptureState { _backMediaWriter } }
        set { withCaptureState { _backMediaWriter = newValue } }
    }
    private var isRecording: Bool {
        get { withCaptureState { _isRecording } }
        set { withCaptureState { _isRecording = newValue } }
    }

    /// Last torch state explicitly set via `setTorch`, per device position,
    /// confined to `sessionQueue`. AVCaptureDevice turns the torch off
    /// whenever the session stops or the active format changes (the
    /// cost-downgrade loop and pressure handling both change formats), so
    /// the stored state is re-applied after every reconfiguration this
    /// session controls.
    private var storedTorch: [AVCaptureDevice.Position: Bool] = [:]

    // Auto-capture. The timer is sessionQueue-confined; the frame-interval
    // fields are advanced per-frame in `captureOutput`, so they live under
    // the capture-state lock (see `frameIntervalCaptureDue`).
    private var autoCaptureTimer: DispatchSourceTimer?
    private var _autoCaptureFrameCounter: Int = 0
    private var _autoCaptureFrameInterval: Int?

    /// In-flight photo captures keyed by their settings' uniqueID.
    /// `AVCapturePhotoOutput` does not retain capture delegates, so each
    /// capture's `PhotoCaptureDelegate` is kept alive here until its final
    /// callback. Entries are added on `sessionQueue` (every capture starts
    /// there, see `capturePhoto`) and removed on the photo output's delegate
    /// queue, hence the lock.
    private let photoDelegatesLock = NSLock()
    private var photoDelegates: [Int64: PhotoCaptureDelegate] = [:]

    // Frame analysis — one analyzer per analyzed stream. Each owns its own
    // native detector context; the frame-differencing state must never be
    // shared across streams. Written on sessionQueue, read per-frame in
    // `captureOutput` — all access goes through the capture-state lock.
    private var _backFrameAnalyzer: FrameAnalyzer?
    private var _frontFrameAnalyzer: FrameAnalyzer?
    private var backFrameAnalyzer: FrameAnalyzer? {
        get { withCaptureState { _backFrameAnalyzer } }
        set { withCaptureState { _backFrameAnalyzer = newValue } }
    }
    private var frontFrameAnalyzer: FrameAnalyzer? {
        get { withCaptureState { _frontFrameAnalyzer } }
        set { withCaptureState { _frontFrameAnalyzer = newValue } }
    }

    // Session-level guard for auto-photos, accessed only on sessionQueue.
    // With `both` cameras analyzing, each analyzer debounces independently,
    // so without this a single event could capture one photo per camera.
    // The window is the action config's photoIntervalMs when set, falling
    // back to the event debounce (one photo per debounced event).
    private var lastAutoPhotoNs: UInt64 = 0
    private var autoPhotoIntervalMs: Int64 = 3000

    // Detection-triggered recording, all state confined to sessionQueue.
    // Recording spans both cameras, so — unlike streaming — the auto-stop is
    // session-level: a detection on either camera extends the same window.
    /// Pending auto-stop for the active recording. A single slot is enough
    /// because only one recording runs at a time: it holds either a manual
    /// recording's max-duration stop or a detection recording's sliding
    /// auto-stop (each detection event cancels + reschedules it). Manual
    /// stopRecording cancels whichever is pending.
    private var recordingAutoStopWorkItem: DispatchWorkItem?
    /// Whether the active recording was started by a detection event. Only
    /// such recordings are auto-stopped; manual ones are never touched.
    private var isDetectionTriggeredRecording = false
    /// Hard cap deadline for a detection-started recording, derived from the
    /// action config's maxRecordingDurationMs at recording start. Sliding
    /// extensions are clamped so they never schedule past it. Nil = uncapped.
    private var detectionRecordingCapDeadline: DispatchTime?

    // Frame streaming — one streamer per camera stream so detection-triggered
    // streaming follows the camera that detected. Manual startStreaming keeps
    // its historical behavior and targets the back camera. Each streamer has
    // its own auto-stop work item (sessionQueue-confined); the streamer
    // references themselves are read per-frame in `captureOutput`, so their
    // access goes through the capture-state lock.
    private var _frameStreamer: FrameStreamer?
    private var _frontFrameStreamer: FrameStreamer?
    private var frameStreamer: FrameStreamer? {
        get { withCaptureState { _frameStreamer } }
        set { withCaptureState { _frameStreamer = newValue } }
    }
    private var frontFrameStreamer: FrameStreamer? {
        get { withCaptureState { _frontFrameStreamer } }
        set { withCaptureState { _frontFrameStreamer = newValue } }
    }
    private var streamAutoStopWorkItem: DispatchWorkItem?
    private var frontStreamAutoStopWorkItem: DispatchWorkItem?

    /// Default auto-stop window for detection-triggered streaming when no
    /// stream config is provided.
    private static let defaultDetectionStreamDurationMs: Int64 = 10_000

    // Resolution
    private let targetWidth: Int
    private let targetHeight: Int

    // MARK: - Init

    // Init-config stabilization (F1.6), applied at connection wiring.
    // Dual mode manages fps itself (hardware-cost stepping), so the
    // config fps is not pinned here.
    private let preferredStabilization: AVCaptureVideoStabilizationMode

    init(
        frontCameraId: String,
        backCameraId: String,
        frontTexture: FlutterCameraTexture,
        backTexture: FlutterCameraTexture,
        frontTextureId: Int64,
        backTextureId: Int64,
        textureRegistry: FlutterTextureRegistry,
        flutterApi: DuetMediaFlutterApi,
        width: Int,
        height: Int,
        stabilization: String? = nil
    ) {
        self.preferredStabilization = stabilizationMode(from: stabilization)
        self.frontCameraId = frontCameraId
        self.backCameraId = backCameraId
        self.frontTexture = frontTexture
        self.backTexture = backTexture
        self.frontTextureId = frontTextureId
        self.backTextureId = backTextureId
        self.textureRegistry = textureRegistry
        self.flutterApi = flutterApi
        self.targetWidth = width
        self.targetHeight = height
        super.init()
        registerSessionObservers()
        // Configure on the session queue so it is serialized with start/stop.
        sessionQueue.async { [weak self] in
            self?.configureCaptureSession()
        }
    }

    // MARK: - CameraSessionProtocol

    func startPreview() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.previewIntended = true
            if !self.multiCamSession.isRunning {
                self.multiCamSession.startRunning()
                self.reapplyStoredTorchOnSessionQueue()
                self.sendStateChanged("previewing")
            }
        }
    }

    func startRecording(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?, videoCodec: String?, timelapseSpeed: Double?
    ) {
        // Hop to sessionQueue so the !isRecording guard is not a
        // check-then-act race against the detection-triggered recording path
        // (which runs on sessionQueue and calls the OnSessionQueue variant
        // directly).
        sessionQueue.async { [weak self] in
            self?.startRecordingOnSessionQueue(
                outputDirectory: outputDirectory,
                videoBitrate: videoBitrate,
                maxDurationMs: maxDurationMs,
                audioEnabled: audioEnabled,
                videoCodec: videoCodec,
                timelapseSpeed: timelapseSpeed
            )
        }
    }

    /// Must run on `sessionQueue`.
    private func startRecordingOnSessionQueue(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?, videoCodec: String? = nil,
        timelapseSpeed: Double? = nil
    ) {
        guard !isRecording else { return }

        let dir = outputDirectory ?? NSTemporaryDirectory()
        let timestamp = Int(Date().timeIntervalSince1970 * 1000)

        let frontURL = URL(fileURLWithPath: dir).appendingPathComponent("duet_\(frontCameraId)_\(timestamp).mp4")
        let backURL = URL(fileURLWithPath: dir).appendingPathComponent("duet_\(backCameraId)_\(timestamp).mp4")

        do {
            // The same bitrate applies to both writers: each camera encodes
            // its own file at the requested rate. Upright rotations are
            // computed per camera at recording start from the display
            // rotation the plugin tracks (see uprightRotationDegrees). The
            // front writer skips the audio track: the single microphone only
            // routes to the back (primary) writer, and an audio input that
            // never receives buffers would end the file with a starved AAC
            // track. [audioEnabled] (nil = true) therefore only governs the
            // back writer's audio track.
            let rotation = displayRotationDegrees
            let fWriter = MediaFileWriter()
            try fWriter.startWriting(
                to: frontURL,
                width: targetWidth,
                height: targetHeight,
                bitrate: videoBitrate,
                rotationDegrees: Int(uprightRotationDegrees(
                    lensDirection: .front, displayRotationDegrees: rotation
                )),
                includeAudio: false,
                videoCodec: videoCodec,
                timelapseSpeed: timelapseSpeed
            )
            frontMediaWriter = fWriter

            let bWriter = MediaFileWriter()
            try bWriter.startWriting(
                to: backURL,
                width: targetWidth,
                height: targetHeight,
                bitrate: videoBitrate,
                rotationDegrees: Int(uprightRotationDegrees(
                    lensDirection: .back, displayRotationDegrees: rotation
                )),
                // Timelapse is video-only: sped-up audio is noise.
                includeAudio: (audioEnabled ?? true)
                    && (timelapseSpeed ?? 0) <= 1.0,
                videoCodec: videoCodec,
                timelapseSpeed: timelapseSpeed
            )
            backMediaWriter = bWriter

            isRecording = true
            sendStateChanged("recording")
            // Manual max-duration auto-stop. It shares the single work-item
            // slot with the detection auto-stop — safe because only one
            // recording (manual or detection) runs at a time. The stop goes
            // through the normal stopRecording path so videoFileReady fires
            // for both cameras.
            if let maxMs = maxDurationMs {
                scheduleRecordingAutoStopOnSessionQueue(
                    at: .now() + .milliseconds(Int(maxMs))
                )
            }
        } catch {
            frontMediaWriter?.cancelWriting()
            backMediaWriter?.cancelWriting()
            frontMediaWriter = nil
            backMediaWriter = nil
            sendError(
                message: "Failed to start dual recording: \(error.localizedDescription)",
                code: "RECORDING_START_FAILED"
            )
        }
    }

    func pauseRecording() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.isRecording else { return }
            self.frontMediaWriter?.pause()
            self.backMediaWriter?.pause()
            self.sendStateChanged("paused")
        }
    }

    func resumeRecording() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.isRecording else { return }
            self.frontMediaWriter?.resume()
            self.backMediaWriter?.resume()
            self.sendStateChanged("recording")
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            self?.stopRecordingOnSessionQueue()
        }
    }

    /// Must run on `sessionQueue` — serialized with startRecording and the
    /// detection auto-stop so the isRecording guard cannot race them.
    private func stopRecordingOnSessionQueue() {
        guard isRecording else { return }
        isRecording = false
        // The recording is ending (manually or via the detection auto-stop
        // itself), so any pending auto-stop no longer applies.
        cancelRecordingAutoStopOnSessionQueue()

        let api = flutterApi
        let fCamId = frontCameraId
        let bCamId = backCameraId
        let group = DispatchGroup()

        group.enter()
        frontMediaWriter?.finishWriting { url, error in
            Self.sendWriterResultViaApi(
                api, url: url, error: error, cameraId: fCamId
            )
            group.leave()
        }

        group.enter()
        backMediaWriter?.finishWriting { url, error in
            Self.sendWriterResultViaApi(
                api, url: url, error: error, cameraId: bCamId
            )
            group.leave()
        }

        group.notify(queue: .main) {
            let stateEvent = ApiCaptureEvent(
                type: "stateChanged",
                stateName: "previewing"
            )
            api.onCaptureEvent(event: stateEvent) { _ in }
        }

        frontMediaWriter = nil
        backMediaWriter = nil
    }

    func stopPreview() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.previewIntended = false
            if self.multiCamSession.isRunning {
                self.multiCamSession.stopRunning()
                self.sendStateChanged("initialized")
            }
        }
    }

    func perfStats() -> [ApiCameraPerfStats] {
        [backFrameAnalyzer?.perfStats(), frontFrameAnalyzer?.perfStats()]
            .compactMap { $0 }
    }

    func switchCamera(
        to cameraId: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        // A dual session already runs both cameras — there is nothing to
        // switch to; the Flutter side picks which texture to feature.
        completion(.failure(PigeonError(
            code: "unsupported",
            message: "switchCamera is not available in dual mode",
            details: nil)))
    }

    func takePicture(
        cameraId: String?,
        jpegQuality: Int64?,
        flashMode: String?,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self = self else {
                completion(.failure(PigeonError(
                    code: "PHOTO_CAPTURE_FAILED",
                    message: "Session released",
                    details: nil)))
                return
            }
            let targetId = cameraId ?? self.backCameraId
            let photoOutput = targetId == self.frontCameraId
                ? self.frontPhotoOutput
                : self.backPhotoOutput
            // Same settings helper as detection photos: an explicit quality
            // requests JPEG at quality/100; nil keeps the platform defaults.
            let settings = detectionPhotoSettings(
                for: photoOutput, jpegQuality: jpegQuality
            )
            applyFlashMode(flashMode, to: settings, output: photoOutput)
            self.capturePhoto(
                with: settings,
                from: photoOutput,
                cameraId: targetId,
                directory: nil,
                completion: completion
            )
        }
    }

    /// Must run on `sessionQueue`. Whether [photoOutput] can take a capture
    /// right now: it is attached to the session and has a video connection
    /// that is enabled and active. `AVCapturePhotoOutput.capturePhoto` raises
    /// an Objective-C exception (a crash, not a throw) when that does not
    /// hold, which is the case for a camera whose `configureCamera` returned
    /// before its photo output and photo connection were added.
    private func photoOutputIsReadyOnSessionQueue(
        _ photoOutput: AVCapturePhotoOutput
    ) -> Bool {
        guard multiCamSession.outputs.contains(where: { $0 === photoOutput }),
              let connection = photoOutput.connection(with: .video)
        else { return false }
        return connection.isEnabled && connection.isActive
    }

    /// Must run on `sessionQueue`, so a capture can never land inside a
    /// begin/commitConfiguration pair. Starts one photo capture with its own
    /// `PhotoCaptureDelegate`, retained in `photoDelegates` until the
    /// capture's final callback (the output does not retain delegates).
    /// Concurrent captures from different triggers each keep their own
    /// camera id, directory and completion.
    ///
    /// A nil [completion] means an auto/detection capture: the result is
    /// delivered as a `photoCaptured` or error capture event instead.
    ///
    /// When [photoOutput] is not ready (see
    /// `photoOutputIsReadyOnSessionQueue`) no capture is started and the
    /// failure is reported once with the `PHOTO_CAPTURE_FAILED` code: through
    /// [completion] when there is one, as an error capture event otherwise.
    private func capturePhoto(
        with settings: AVCapturePhotoSettings,
        from photoOutput: AVCapturePhotoOutput,
        cameraId: String,
        directory: String?,
        completion: ((Result<String, Error>) -> Void)?
    ) {
        guard photoOutputIsReadyOnSessionQueue(photoOutput) else {
            let message = "Photo capture unavailable: camera \(cameraId) "
                + "has no active video connection"
            if let completion = completion {
                completion(.failure(PigeonError(
                    code: "PHOTO_CAPTURE_FAILED",
                    message: message,
                    details: nil)))
            } else {
                sendError(
                    message: message,
                    code: "PHOTO_CAPTURE_FAILED",
                    cameraId: cameraId
                )
            }
            return
        }
        let delegate = PhotoCaptureDelegate(
            uniqueID: settings.uniqueID,
            cameraId: cameraId,
            directory: directory,
            completion: { [weak self] result in
                if let completion = completion {
                    completion(result)
                    return
                }
                guard let self = self else { return }
                switch result {
                case .success(let filePath):
                    let event = ApiCaptureEvent(
                        type: "photoCaptured",
                        filePath: filePath,
                        cameraId: cameraId
                    )
                    DispatchQueue.main.async { [weak self] in
                        self?.flutterApi.onCaptureEvent(event: event) { _ in }
                    }
                case .failure(let error):
                    self.sendError(
                        message: error.localizedDescription,
                        code: "PHOTO_CAPTURE_FAILED",
                        cameraId: cameraId
                    )
                }
            },
            onFinished: { [weak self] uniqueID in
                guard let self = self else { return }
                self.photoDelegatesLock.lock()
                self.photoDelegates[uniqueID] = nil
                self.photoDelegatesLock.unlock()
            }
        )
        photoDelegatesLock.lock()
        photoDelegates[settings.uniqueID] = delegate
        photoDelegatesLock.unlock()
        photoOutput.capturePhoto(with: settings, delegate: delegate)
    }

    func startAutoCapture(config: ApiAutoCaptureConfig) {
        sessionQueue.async { [weak self] in
            self?.startAutoCaptureOnSessionQueue(config: config)
        }
    }

    func stopAutoCapture() {
        sessionQueue.async { [weak self] in
            self?.stopAutoCaptureOnSessionQueue()
        }
    }

    /// Must run on `sessionQueue`.
    private func startAutoCaptureOnSessionQueue(config: ApiAutoCaptureConfig) {
        stopAutoCaptureOnSessionQueue()

        switch config.type {
        case .timed:
            let intervalMs = config.intervalMs.map { Int($0) } ?? 5000
            let timer = DispatchSource.makeTimerSource(queue: backVideoQueue)
            timer.schedule(deadline: .now() + .milliseconds(intervalMs),
                           repeating: .milliseconds(intervalMs))
            timer.setEventHandler { [weak self] in
                self?.captureAutoPhoto()
            }
            timer.resume()
            autoCaptureTimer = timer
        case .frameInterval:
            withCaptureState {
                _autoCaptureFrameInterval = config.frameCount.map { Int($0) } ?? 30
                _autoCaptureFrameCounter = 0
            }
        }
    }

    /// Must run on `sessionQueue`.
    private func stopAutoCaptureOnSessionQueue() {
        autoCaptureTimer?.cancel()
        autoCaptureTimer = nil
        withCaptureState {
            _autoCaptureFrameInterval = nil
            _autoCaptureFrameCounter = 0
        }
    }

    /// Called per back-camera frame from `captureOutput`: advances the
    /// frame-interval counter and reports whether an auto photo is due. One
    /// lock scope, so a concurrent start/stopAutoCapture reset can never
    /// interleave mid-update.
    private func frameIntervalCaptureDue() -> Bool {
        withCaptureState {
            guard let interval = _autoCaptureFrameInterval else { return false }
            _autoCaptureFrameCounter += 1
            guard _autoCaptureFrameCounter >= interval else { return false }
            _autoCaptureFrameCounter = 0
            return true
        }
    }

    func setDetectionModel(
        modelPath: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let analyzers = [self.backFrameAnalyzer, self.frontFrameAnalyzer]
                .compactMap { $0 }
            guard !analyzers.isEmpty else {
                completion(.failure(PigeonError(
                    code: "no_analysis",
                    message: "setDetectionModel requires active frame analysis",
                    details: nil
                )))
                return
            }
            // Each analyzer loads on its own worker; resolve once every
            // load has landed, failing with the first error seen (the
            // failed analyzer keeps its previous model).
            let lock = NSLock()
            var pending = analyzers.count
            var firstError: String?
            for analyzer in analyzers {
                analyzer.setModel(path: modelPath) { loaded, error in
                    lock.lock()
                    if !loaded && firstError == nil { firstError = error }
                    pending -= 1
                    let finished = pending == 0
                    let failure = firstError
                    lock.unlock()
                    guard finished else { return }
                    completion(failure.map { message in
                        .failure(PigeonError(
                            code: "model_load_failed",
                            message: message,
                            details: nil
                        ))
                    } ?? .success(()))
                }
            }
        }
    }

    func startFrameAnalysis(config: ApiFrameAnalysisConfig, flutterApi: DuetMediaFlutterApi) {
        sessionQueue.async { [weak self] in
            self?.startFrameAnalysisOnSessionQueue(
                config: config, flutterApi: flutterApi
            )
        }
    }

    /// Must run on `sessionQueue`.
    private func startFrameAnalysisOnSessionQueue(
        config: ApiFrameAnalysisConfig, flutterApi: DuetMediaFlutterApi
    ) {
        stopFrameAnalysisOnSessionQueue()
        // Each selected stream gets its own analyzer (and native detector
        // context) so per-stream motion state stays independent.
        let target = config.camera ?? .back
        // Photo cadence: an explicit photoIntervalMs wins; otherwise fall
        // back to the event debounce — at most one photo per debounced event.
        autoPhotoIntervalMs = config.actions?.photoIntervalMs
            ?? config.debounceMs
            ?? 3000
        lastAutoPhotoNs = 0
        if target == .back || target == .both {
            backFrameAnalyzer = makeAnalyzer(
                config: config,
                flutterApi: flutterApi,
                lensDirection: .back,
                cameraId: backCameraId
            )
        }
        if target == .front || target == .both {
            frontFrameAnalyzer = makeAnalyzer(
                config: config,
                flutterApi: flutterApi,
                lensDirection: .front,
                cameraId: frontCameraId
            )
        }
    }

    func setAnalysisSuspended(_ suspended: Bool) {
        backFrameAnalyzer?.suspended = suspended
        frontFrameAnalyzer?.suspended = suspended
    }

    func stopFrameAnalysis() {
        sessionQueue.async { [weak self] in
            self?.stopFrameAnalysisOnSessionQueue()
        }
    }

    /// Must run on `sessionQueue`. Stops frame analysis. Detection-triggered
    /// streams and a detection-started recording must not outlive the
    /// analyzers that drive (and extend) them: streams stop, the pending
    /// recording auto-stop is cancelled, and a detection-started recording is
    /// stopped through the normal stopRecording path — videoFileReady events
    /// still fire. A manually-started recording is left running.
    private func stopFrameAnalysisOnSessionQueue() {
        backFrameAnalyzer?.stop()
        backFrameAnalyzer = nil
        frontFrameAnalyzer?.stop()
        frontFrameAnalyzer = nil
        stopAllStreamersOnSessionQueue()
        finishDetectionRecordingOnSessionQueue()
    }

    func startStreaming(config: ApiStreamConfig) {
        // Manual streaming honors the camera target (default back): `.both`
        // starts both streamers concurrently — frames are distinguished by
        // cameraId. A manual start replaces any active streamer on each
        // selected camera; durationMs nil means stream until stopStreaming().
        // Each selected camera gets its own auto-stop window.
        let target = config.camera ?? .back
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if target == .back || target == .both {
                self.startStreamerOnSessionQueue(
                    config: config,
                    durationMs: config.durationMs,
                    lensDirection: .back
                )
            }
            if target == .front || target == .both {
                self.startStreamerOnSessionQueue(
                    config: config,
                    durationMs: config.durationMs,
                    lensDirection: .front
                )
            }
        }
    }

    func stopStreaming() {
        sessionQueue.async { [weak self] in
            self?.stopAllStreamersOnSessionQueue()
        }
    }

    func releaseSession() {
        NotificationCenter.default.removeObserver(self)
        // Tear down synchronously (and on sessionQueue, serialized with every
        // other state mutation) before the coordinator unregisters the
        // textures. An active recording is cancelled, not finalized: release
        // is teardown, so no videoFileReady fires.
        sessionQueue.sync {
            previewIntended = false
            stopAutoCaptureOnSessionQueue()
            cancelRecordingAutoStopOnSessionQueue()
            if isRecording {
                isRecording = false
                frontMediaWriter?.cancelWriting()
                backMediaWriter?.cancelWriting()
                frontMediaWriter = nil
                backMediaWriter = nil
            }
            backFrameAnalyzer?.stop()
            backFrameAnalyzer = nil
            frontFrameAnalyzer?.stop()
            frontFrameAnalyzer = nil
            stopAllStreamersOnSessionQueue()
            systemPressureObservations.forEach { $0.invalidate() }
            systemPressureObservations.removeAll()
            if multiCamSession.isRunning {
                multiCamSession.stopRunning()
            }
        }
    }

    // MARK: - Camera Controls (all device mutation on sessionQueue)

    func setTorch(
        enabled: Bool, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(self.controlDeviceOnSessionQueue(cameraId).flatMap { device in
                let result = applyTorch(enabled: enabled, to: device)
                if case .success = result {
                    self.storedTorch[device.position] = enabled
                }
                return result
            })
        }
    }

    func setZoom(
        zoom: Double, cameraId: String?, rampDurationMs: Int64?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(self.controlDeviceOnSessionQueue(cameraId).flatMap { device in
                if let ms = rampDurationMs, ms > 0 {
                    return applyZoomRamp(zoom, durationMs: ms, to: device)
                }
                return applyZoom(zoom, to: device)
            })
        }
    }

    func setExposureOffset(
        offset: Double, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(self.controlDeviceOnSessionQueue(cameraId).flatMap { device in
                applyExposureOffset(offset, to: device)
            })
        }
    }
    func setFocusMode(
        mode: String, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(self.controlDeviceOnSessionQueue(cameraId).flatMap { device in
                applyFocusLock(mode == "locked", to: device)
            })
        }
    }

    func setExposureMode(
        mode: String, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(self.controlDeviceOnSessionQueue(cameraId).flatMap { device in
                applyExposureLock(mode == "locked", to: device)
            })
        }
    }


    func setFocusPoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(self.controlDeviceOnSessionQueue(cameraId).flatMap { device in
                applyFocusPoint(
                    self.sensorPointOnSessionQueue(x: x, y: y, device: device),
                    to: device
                )
            })
        }
    }

    func setExposurePoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(self.controlDeviceOnSessionQueue(cameraId).flatMap { device in
                applyExposurePoint(
                    self.sensorPointOnSessionQueue(x: x, y: y, device: device),
                    to: device
                )
            })
        }
    }

    /// Must run on `sessionQueue`. Resolves [requestedId] to the front or
    /// back device (nil = back, matching the host-API default), failing when
    /// it names neither camera or the device was never configured.
    private func controlDeviceOnSessionQueue(
        _ requestedId: String?
    ) -> Result<AVCaptureDevice, Error> {
        let targetId = requestedId ?? backCameraId
        let device: AVCaptureDevice?
        if targetId == frontCameraId {
            device = frontDevice
        } else if targetId == backCameraId {
            device = backDevice
        } else {
            return .failure(PigeonError(
                code: "camera_not_found",
                message: "Camera \(targetId) is not part of this dual session",
                details: nil
            ))
        }
        guard let device = device else {
            return .failure(PigeonError(
                code: "camera_not_ready",
                message: "Camera \(targetId) device is not configured",
                details: nil
            ))
        }
        return .success(device)
    }

    /// Must run on `sessionQueue` (reads the owned video connections'
    /// mirroring). Maps nullable upright-preview coordinates into
    /// AVFoundation's landscape sensor point-of-interest space for [device]
    /// (nil in → nil out = reset). See `sensorPointOfInterest` for the
    /// transform derivation; the front stream's connection mirroring is
    /// undone there.
    private func sensorPointOnSessionQueue(
        x: Double?, y: Double?, device: AVCaptureDevice
    ) -> CGPoint? {
        guard let x = x, let y = y else { return nil }
        let isFront = device.position == .front
        let connection = isFront ? frontVideoConnection : backVideoConnection
        return sensorPointOfInterest(
            normalizedX: x,
            normalizedY: y,
            lensDirection: isFront ? .front : .back,
            displayRotationDegrees: displayRotationDegrees,
            isMirrored: connection?.isVideoMirrored ?? false
        )
    }

    /// Must run on `sessionQueue`. Re-applies the last explicit torch state
    /// per device after a session restart (the torch resets to off when the
    /// session stops). Format changes re-apply inline in `reduceResolution`.
    /// Best effort: losing the torch across an interruption is not worth an
    /// error event.
    private func reapplyStoredTorchOnSessionQueue() {
        for (position, enabled) in storedTorch {
            guard let device = position == .front ? frontDevice : backDevice
            else { continue }
            let mode: AVCaptureDevice.TorchMode = enabled ? .on : .off
            guard device.hasTorch, device.isTorchModeSupported(mode) else {
                continue
            }
            do {
                try device.lockForConfiguration()
                device.torchMode = mode
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Session Notifications

    /// Registers for interruption/runtime-error notifications on this
    /// session instance. Removed in `releaseSession`. All handler work hops
    /// to `sessionQueue`; only Notification parsing happens on the posting
    /// thread.
    private func registerSessionObservers() {
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(sessionWasInterrupted(_:)),
            name: .AVCaptureSessionWasInterrupted,
            object: multiCamSession
        )
        center.addObserver(
            self,
            selector: #selector(sessionInterruptionEnded(_:)),
            name: .AVCaptureSessionInterruptionEnded,
            object: multiCamSession
        )
        center.addObserver(
            self,
            selector: #selector(sessionRuntimeError(_:)),
            name: .AVCaptureSessionRuntimeError,
            object: multiCamSession
        )
    }

    @objc private func sessionWasInterrupted(_ notification: Notification) {
        let reason = (notification.userInfo?[AVCaptureSessionInterruptionReasonKey]
            as? NSNumber)
            .flatMap { AVCaptureSession.InterruptionReason(rawValue: $0.intValue) }
        sessionQueue.async { [weak self] in
            self?.sendError(
                message: "Capture session interrupted: "
                    + describeInterruptionReason(reason),
                code: "camera_interrupted",
                reason: interruptionLossReason(reason)
            )
        }
    }

    @objc private func sessionInterruptionEnded(_ notification: Notification) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.sendCameraAvailable(self.backCameraId)
            self.sendCameraAvailable(self.frontCameraId)
            guard self.previewIntended, !self.multiCamSession.isRunning else { return }
            self.multiCamSession.startRunning()
            self.reapplyStoredTorchOnSessionQueue()
            self.sendStateChanged("previewing")
        }
    }

    @objc private func sessionRuntimeError(_ notification: Notification) {
        let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if error?.code == .mediaServicesWereReset {
                // Media services restarted: the session object survives —
                // restart capture if the preview is supposed to be running.
                if self.previewIntended, !self.multiCamSession.isRunning {
                    self.multiCamSession.startRunning()
                    self.reapplyStoredTorchOnSessionQueue()
                    self.sendStateChanged("previewing")
                }
            } else {
                self.sendError(
                    message: "Camera runtime error: "
                        + (error?.localizedDescription ?? "unknown"),
                    code: "camera_runtime_error",
                    reason: runtimeErrorLossReason(error)
                )
            }
        }
    }

    // MARK: - Frame Analysis

    /// Builds a configured analyzer bound to one camera stream. Detection
    /// actions target that stream's camera: a detection photographs and/or
    /// streams the detecting camera (recording always spans both).
    private func makeAnalyzer(
        config: ApiFrameAnalysisConfig,
        flutterApi: DuetMediaFlutterApi,
        lensDirection: ApiLensDirection,
        cameraId: String
    ) -> FrameAnalyzer {
        // Captured by the analyzer's event closure so the action sets and
        // stream parameters live exactly as long as the analysis they belong
        // to. The analyzer only fires when the winning class's resolved
        // action set enables at least one action; the same resolution
        // (per-class override first, config default otherwise — F2.4)
        // happens again here to pick what actually runs.
        let actions = config.actions
        let classActions = Dictionary(
            uniqueKeysWithValues: (config.classActions ?? []).map {
                ($0.classId, $0.actions)
            }
        )
        let stream = config.stream
        let analyzer = FrameAnalyzer(
            flutterApi: flutterApi,
            lensDirection: lensDirection,
            cameraId: cameraId
        ) { [weak self] classId in
            guard let self = self,
                let actions = classActions[classId] ?? actions
            else { return }
            self.handleDetectionEvent(
                actions: actions,
                stream: stream,
                lensDirection: lensDirection,
                cameraId: cameraId
            )
        }
        // Surface analyzer load-time errors (e.g. a failed model load) to
        // Dart as capture error events. Wired before configure() so the
        // load attempt inside it is already covered.
        analyzer.onAnalyzerError = { [weak self] code, message in
            self?.sendError(message: message, code: code, cameraId: cameraId)
        }
        analyzer.configure(config: config)
        return analyzer
    }

    // MARK: - Detection Actions

    /// Executes every enabled detection action for the detecting camera.
    /// Called from the analyzer's debounced event callback (that camera's
    /// video queue); photo dedupe and recording state hop to the session
    /// queue.
    private func handleDetectionEvent(
        actions: ApiDetectionActionConfig,
        stream: ApiStreamConfig?,
        lensDirection: ApiLensDirection,
        cameraId: String
    ) {
        if actions.takePhoto == true {
            // Cross-camera dedupe on the session queue: both analyzers route
            // here, first one in the photo interval window (photoIntervalMs,
            // falling back to the event debounce) wins.
            let directory = actions.photoOutputDirectory
            let jpegQuality = actions.photoJpegQuality
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                let now = DispatchTime.now().uptimeNanoseconds
                let windowNs = UInt64(self.autoPhotoIntervalMs) * 1_000_000
                guard now &- self.lastAutoPhotoNs >= windowNs else { return }
                self.lastAutoPhotoNs = now
                self.captureDetectionPhoto(
                    targetCameraId: cameraId,
                    directory: directory,
                    jpegQuality: jpegQuality
                )
            }
        }
        if actions.startRecording == true {
            let directory = actions.videoOutputDirectory
            let durationMs = actions.recordingDurationMs
            let maxDurationMs = actions.maxRecordingDurationMs
            let videoBitrate = actions.videoBitrate
            sessionQueue.async { [weak self] in
                self?.handleDetectionTriggeredRecordingOnSessionQueue(
                    outputDirectory: directory,
                    durationMs: durationMs,
                    maxDurationMs: maxDurationMs,
                    videoBitrate: videoBitrate
                )
            }
        }
        if actions.startStreaming == true {
            handleDetectionTriggeredStreaming(
                stream: stream,
                lensDirection: lensDirection
            )
        }
    }

    /// Must run on `sessionQueue` (it starts a capture, see `capturePhoto`).
    /// Captures a detection-triggered photo from the detecting camera
    /// through the auto-capture path so a `photoCaptured` event reaches
    /// Dart. [directory] overrides the platform temp dir for this capture
    /// (created on demand; nil — or a directory that cannot be created —
    /// keeps the default). [jpegQuality] (1–100) requests an explicit JPEG
    /// quality; nil — or an output without JPEG support — keeps the
    /// platform-default settings.
    private func captureDetectionPhoto(
        targetCameraId: String, directory: String?, jpegQuality: Int64?
    ) {
        let photoOutput = targetCameraId == frontCameraId
            ? frontPhotoOutput
            : backPhotoOutput
        let settings = detectionPhotoSettings(
            for: photoOutput, jpegQuality: jpegQuality
        )
        capturePhoto(
            with: settings,
            from: photoOutput,
            cameraId: targetCameraId,
            directory: ensureOutputDirectory(directory),
            completion: nil
        )
    }

    /// Must run on `sessionQueue`. Starts a detection-triggered recording
    /// when idle, or — only when the active recording was itself started by
    /// detection — extends its auto-stop window. A manually-started recording
    /// is never auto-stopped or extended.
    ///
    /// [maxDurationMs] becomes a hard cap fixed at recording start: sliding
    /// extensions never schedule past it. [videoBitrate] is applied to both
    /// writers. Both are read only when the recording starts.
    private func handleDetectionTriggeredRecordingOnSessionQueue(
        outputDirectory: String?,
        durationMs: Int64?,
        maxDurationMs: Int64?,
        videoBitrate: Int64?
    ) {
        if !isRecording {
            // maxDurationMs is enforced via the cap deadline below (clamping
            // every extension), not via startRecording's manual auto-stop.
            // Detection recordings always keep audio (audioEnabled nil=true).
            startRecordingOnSessionQueue(
                outputDirectory: ensureOutputDirectory(outputDirectory),
                videoBitrate: videoBitrate,
                maxDurationMs: nil,
                audioEnabled: nil
            )
            // startRecording reports failures itself; only flag success.
            isDetectionTriggeredRecording = isRecording
            if isDetectionTriggeredRecording {
                detectionRecordingCapDeadline = maxDurationMs.map {
                    .now() + .milliseconds(Int($0))
                }
            }
        }
        guard isDetectionTriggeredRecording else { return }
        scheduleRecordingAutoStopOnSessionQueue(afterMs: durationMs)
    }

    /// Must run on `sessionQueue`. Cancels any pending recording auto-stop
    /// and reschedules it at min(now + [afterMs], hard cap). The auto-stop
    /// goes through the normal stopRecording path so videoFileReady fires
    /// for both cameras. A nil [afterMs] with no cap records until
    /// stopRecording(); a nil [afterMs] with a cap set schedules the cap
    /// directly.
    private func scheduleRecordingAutoStopOnSessionQueue(afterMs: Int64?) {
        recordingAutoStopWorkItem?.cancel()
        recordingAutoStopWorkItem = nil
        let sliding = afterMs.map { DispatchTime.now() + .milliseconds(Int($0)) }
        let deadline: DispatchTime?
        switch (sliding, detectionRecordingCapDeadline) {
        case let (slide?, cap?): deadline = min(slide, cap)
        case let (slide?, nil): deadline = slide
        case let (nil, cap?): deadline = cap
        case (nil, nil): deadline = nil
        }
        guard let deadline = deadline else { return }
        scheduleRecordingAutoStopOnSessionQueue(at: deadline)
    }

    /// Must run on `sessionQueue`. Replaces the pending auto-stop with one
    /// firing at [deadline]. Shared by the manual max-duration stop and the
    /// detection sliding window — a single slot suffices because only one
    /// recording runs at a time.
    private func scheduleRecordingAutoStopOnSessionQueue(at deadline: DispatchTime) {
        recordingAutoStopWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.recordingAutoStopWorkItem = nil
            self.isDetectionTriggeredRecording = false
            self.detectionRecordingCapDeadline = nil
            self.stopRecordingOnSessionQueue()
        }
        recordingAutoStopWorkItem = item
        sessionQueue.asyncAfter(deadline: deadline, execute: item)
    }

    /// Must run on `sessionQueue`.
    private func cancelRecordingAutoStopOnSessionQueue() {
        recordingAutoStopWorkItem?.cancel()
        recordingAutoStopWorkItem = nil
        isDetectionTriggeredRecording = false
        detectionRecordingCapDeadline = nil
    }

    /// Must run on `sessionQueue`. Cancels the pending auto-stop and stops a
    /// detection-started recording through the normal stopRecording path.
    /// Manually-started recordings are untouched.
    private func finishDetectionRecordingOnSessionQueue() {
        recordingAutoStopWorkItem?.cancel()
        recordingAutoStopWorkItem = nil
        guard isDetectionTriggeredRecording else { return }
        isDetectionTriggeredRecording = false
        detectionRecordingCapDeadline = nil
        stopRecordingOnSessionQueue()
    }

    // MARK: - Frame Streaming

    /// Detection-triggered streaming. Called from the analyzer's action
    /// callback (that camera's video queue); state mutation hops to the
    /// session queue. Streams the camera whose analyzer detected: a front
    /// detection streams the front camera, a back detection streams the back
    /// camera, and both may stream concurrently.
    ///
    /// A nil [stream] config uses defaults with a 10s auto-stop window; an
    /// explicit config with nil durationMs streams until stopStreaming().
    /// Each debounced detection extends that camera's auto-stop window.
    private func handleDetectionTriggeredStreaming(
        stream: ApiStreamConfig?,
        lensDirection: ApiLensDirection
    ) {
        let config = stream ?? ApiStreamConfig()
        let durationMs: Int64? = stream == nil
            ? Self.defaultDetectionStreamDurationMs
            : stream?.durationMs
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let isLive = lensDirection == .front
                ? self.frontFrameStreamer != nil
                : self.frameStreamer != nil
            if isLive {
                // Already streaming: just extend the auto-stop window.
                self.scheduleStreamAutoStopOnSessionQueue(
                    afterMs: durationMs,
                    lensDirection: lensDirection
                )
            } else {
                self.startStreamerOnSessionQueue(
                    config: config,
                    durationMs: durationMs,
                    lensDirection: lensDirection
                )
            }
        }
    }

    /// Must run on `sessionQueue`. Replaces any active streamer on
    /// [lensDirection]'s stream — the same stream that feeds its analyzer.
    /// The other camera's streamer is untouched.
    private func startStreamerOnSessionQueue(
        config: ApiStreamConfig,
        durationMs: Int64?,
        lensDirection: ApiLensDirection
    ) {
        stopStreamerOnSessionQueue(lensDirection: lensDirection)
        // Send the upright rotation Dart should apply to each frame — the
        // same semantic Android uses (it sends the sensor orientation).
        let streamer = FrameStreamer(
            flutterApi: flutterApi,
            cameraId: lensDirection == .front ? frontCameraId : backCameraId,
            rotationDegrees: uprightRotationDegrees(
                lensDirection: lensDirection,
                displayRotationDegrees: displayRotationDegrees
            )
        )
        streamer.configure(config: config)
        if lensDirection == .front {
            frontFrameStreamer = streamer
        } else {
            frameStreamer = streamer
        }
        scheduleStreamAutoStopOnSessionQueue(
            afterMs: durationMs,
            lensDirection: lensDirection
        )
    }

    /// Must run on `sessionQueue`. Stops only [lensDirection]'s streamer.
    private func stopStreamerOnSessionQueue(lensDirection: ApiLensDirection) {
        if lensDirection == .front {
            frontStreamAutoStopWorkItem?.cancel()
            frontStreamAutoStopWorkItem = nil
            frontFrameStreamer?.stop()
            frontFrameStreamer = nil
        } else {
            streamAutoStopWorkItem?.cancel()
            streamAutoStopWorkItem = nil
            frameStreamer?.stop()
            frameStreamer = nil
        }
    }

    /// Must run on `sessionQueue`.
    private func stopAllStreamersOnSessionQueue() {
        stopStreamerOnSessionQueue(lensDirection: .back)
        stopStreamerOnSessionQueue(lensDirection: .front)
    }

    /// Must run on `sessionQueue`. Cancels any pending auto-stop for
    /// [lensDirection]'s streamer and, when [afterMs] is non-nil, schedules a
    /// new one. Each camera's window is independent: one expiring never stops
    /// the other camera's live stream.
    private func scheduleStreamAutoStopOnSessionQueue(
        afterMs: Int64?,
        lensDirection: ApiLensDirection
    ) {
        if lensDirection == .front {
            frontStreamAutoStopWorkItem?.cancel()
            frontStreamAutoStopWorkItem = nil
        } else {
            streamAutoStopWorkItem?.cancel()
            streamAutoStopWorkItem = nil
        }
        guard let ms = afterMs else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.stopStreamerOnSessionQueue(lensDirection: lensDirection)
        }
        if lensDirection == .front {
            frontStreamAutoStopWorkItem = item
        } else {
            streamAutoStopWorkItem = item
        }
        sessionQueue.asyncAfter(
            deadline: .now() + .milliseconds(Int(ms)),
            execute: item
        )
    }

    // MARK: - Event Helpers

    private func sendStateChanged(_ state: String) {
        let event = ApiCaptureEvent(type: "stateChanged", stateName: state)
        DispatchQueue.main.async { [weak self] in
            self?.flutterApi.onCaptureEvent(event: event) { _ in }
        }
    }

    private func sendError(
        message: String,
        code: String? = nil,
        cameraId: String? = nil,
        reason: String? = nil
    ) {
        let event = ApiCaptureEvent(
            type: "error",
            cameraId: cameraId,
            message: message,
            code: code,
            reason: reason
        )
        DispatchQueue.main.async { [weak self] in
            self?.flutterApi.onCaptureEvent(event: event) { _ in }
        }
    }

    /// Tells Dart the camera is usable again after an interruption, so a
    /// consumer that showed the camera as lost can reopen or refresh it.
    private func sendCameraAvailable(_ cameraId: String) {
        let event = ApiCaptureEvent(
            type: "cameraAvailable",
            cameraId: cameraId,
            message: "Camera \(cameraId) is available again"
        )
        DispatchQueue.main.async { [weak self] in
            self?.flutterApi.onCaptureEvent(event: event) { _ in }
        }
    }

    /// Informational (non-error) event — e.g. a quality downgrade applied to
    /// fit the multi-cam hardware budget. Dart layers ignore unknown event
    /// types, so emitting this is always safe.
    private func sendInfo(_ message: String) {
        let event = ApiCaptureEvent(type: "info", message: message)
        DispatchQueue.main.async { [weak self] in
            self?.flutterApi.onCaptureEvent(event: event) { _ in }
        }
    }

    /// Static helper for the finishWriting completions, which capture the api
    /// but not self: emits videoFileReady on success, or a recording_failed
    /// error when the writer finished failed (no playable file exists).
    private static func sendWriterResultViaApi(
        _ api: DuetMediaFlutterApi, url: URL?, error: Error?, cameraId: String
    ) {
        let event: ApiCaptureEvent
        if let url = url {
            event = ApiCaptureEvent(
                type: "videoFileReady",
                filePath: url.path,
                cameraId: cameraId
            )
        } else {
            event = ApiCaptureEvent(
                type: "error",
                cameraId: cameraId,
                message: "Recording failed: "
                    + (error?.localizedDescription ?? "unknown writer error"),
                code: "recording_failed"
            )
        }
        DispatchQueue.main.async {
            api.onCaptureEvent(event: event) { _ in }
        }
    }

    // MARK: - Private

    private func configureCaptureSession() {
        guard AVCaptureMultiCamSession.isMultiCamSupported else {
            sendError(
                message: "Multi-cam not supported on this device",
                code: "MULTI_CAM_NOT_SUPPORTED"
            )
            return
        }

        multiCamSession.beginConfiguration()

        // Back camera
        if let backDevice = findDevice(position: .back) {
            self.backDevice = backDevice
            configureCamera(
                device: backDevice,
                cameraId: backCameraId,
                session: multiCamSession,
                videoOutput: backVideoOutput,
                photoOutput: backPhotoOutput,
                queue: backVideoQueue
            )
        } else {
            sendError(
                message: "Back camera device not found",
                code: "CAMERA_NOT_FOUND",
                cameraId: backCameraId
            )
        }

        // Front camera
        if let frontDevice = findDevice(position: .front) {
            self.frontDevice = frontDevice
            configureCamera(
                device: frontDevice,
                cameraId: frontCameraId,
                session: multiCamSession,
                videoOutput: frontVideoOutput,
                photoOutput: frontPhotoOutput,
                queue: frontVideoQueue
            )
        } else {
            sendError(
                message: "Front camera device not found",
                code: "CAMERA_NOT_FOUND",
                cameraId: frontCameraId
            )
        }

        // Audio stays on the implicit path: a single microphone feeding the
        // one audio data output has no ambiguity to resolve, and implicit
        // connection formation only links inputs/outputs that were BOTH added
        // implicitly — it never touches the no-connections video graph above.
        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice) {
            if multiCamSession.canAddInput(audioInput) {
                multiCamSession.addInput(audioInput)
            }
        }

        // Audio data output
        audioDataOutput.setSampleBufferDelegate(self, queue: audioQueue)
        if multiCamSession.canAddOutput(audioDataOutput) {
            multiCamSession.addOutput(audioDataOutput)
        }

        multiCamSession.commitConfiguration()

        // Verify the committed graph fits the hardware budget — downgrading
        // formats/frame rates until it does — then watch thermal pressure.
        enforceCostBudgetOnSessionQueue()
        observeSystemPressure()
    }

    // MARK: - Cost Budgeting & System Pressure

    /// Whether the current configuration exceeds the device's multi-cam
    /// budget. Costs > 1.0 mean the session will fail to run (hardware) or
    /// will be shut down by the OS under pressure (system pressure).
    private var exceedsCostBudget: Bool {
        multiCamSession.hardwareCost > 1.0
            || multiCamSession.systemPressureCost > 1.0
    }

    /// Must run on `sessionQueue`, after `commitConfiguration`. Downgrade
    /// loop policy, re-checking both costs after every step:
    /// 1. Step the camera with the larger active format down to the next
    ///    smaller multi-cam format (binned formats preferred — they carry a
    ///    lower hardware cost).
    /// 2. Only when neither camera can go lower, shave frame rate
    ///    (30 → 24 → 15 fps floor), again starting with the larger camera.
    /// Stops when the budget fits or nothing is left to downgrade (the OS
    /// may then still refuse to run the session) and emits one informational
    /// event describing what was downgraded.
    private func enforceCostBudgetOnSessionQueue() {
        guard exceedsCostBudget else { return }
        var downgrades: [String] = []
        var attempts = 0
        while exceedsCostBudget && attempts < 12 {
            attempts += 1
            let devices = [backDevice, frontDevice].compactMap { $0 }
                .sorted { activeFormatArea($0) > activeFormatArea($1) }
            var changed = false
            for device in devices where reduceResolution(of: device) {
                downgrades.append("resolution")
                changed = true
                break
            }
            if !changed {
                for device in devices
                where reduceFrameRate(of: device, floorFps: 15) {
                    downgrades.append("frameRate")
                    changed = true
                    break
                }
            }
            if !changed { break }
        }
        if !downgrades.isEmpty {
            sendInfo(
                "Multi-cam configuration downgraded to fit hardware budget "
                    + "(\(downgrades.joined(separator: ", "))); "
                    + "hardwareCost=\(multiCamSession.hardwareCost), "
                    + "systemPressureCost=\(multiCamSession.systemPressureCost)"
            )
        }
    }

    private func formatArea(_ format: AVCaptureDevice.Format) -> Int {
        let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        return Int(dims.width) * Int(dims.height)
    }

    private func activeFormatArea(_ device: AVCaptureDevice) -> Int {
        formatArea(device.activeFormat)
    }

    /// Must run on `sessionQueue`. Steps [device] down to the next smaller
    /// multi-cam format — the largest one below the active format's area,
    /// binned formats first. Returns false when no smaller format exists or
    /// the device cannot be locked.
    private func reduceResolution(of device: AVCaptureDevice) -> Bool {
        let currentArea = activeFormatArea(device)
        let smaller = device.formats.filter {
            $0.isMultiCamSupported && formatArea($0) < currentArea
        }
        let next = smaller.min { a, b in
            if a.isVideoBinned != b.isVideoBinned { return a.isVideoBinned }
            return formatArea(a) > formatArea(b)
        }
        guard let format = next else { return false }
        do {
            try device.lockForConfiguration()
            device.activeFormat = format
            // A format change resets the torch to off; re-apply the user's
            // stored torch state while the configuration lock is held.
            if let torchOn = storedTorch[device.position] {
                let mode: AVCaptureDevice.TorchMode = torchOn ? .on : .off
                if device.hasTorch, device.isTorchModeSupported(mode) {
                    device.torchMode = mode
                }
            }
            device.unlockForConfiguration()
            return true
        } catch {
            return false
        }
    }

    /// Must run on `sessionQueue`. Caps [device]'s frame rate at the next
    /// step down (30 → 24 → 15) via `activeVideoMinFrameDuration`, never
    /// below [floorFps]. Returns false when already at (or below) the floor
    /// or the device cannot be locked.
    private func reduceFrameRate(of device: AVCaptureDevice, floorFps: Double) -> Bool {
        let duration = device.activeVideoMinFrameDuration
        let currentFps: Double
        if duration.isValid && !duration.isIndefinite && duration.seconds > 0 {
            currentFps = 1.0 / duration.seconds
        } else {
            currentFps = device.activeFormat.videoSupportedFrameRateRanges
                .map(\.maxFrameRate).max() ?? 30
        }
        let steps: [Double] = [30, 24, 15]
        guard let next = steps.first(where: { $0 <= currentFps - 1 }),
              next >= floorFps else { return false }
        do {
            try device.lockForConfiguration()
            device.activeVideoMinFrameDuration = CMTime(
                value: 1, timescale: Int32(next)
            )
            device.unlockForConfiguration()
            return true
        } catch {
            return false
        }
    }

    /// Watches `systemPressureState` on both cameras (KVO). Serious/critical
    /// pressure shaves frame rate to relieve it; shutdown stops the session
    /// with an error event. Tokens are invalidated in `releaseSession`.
    private func observeSystemPressure() {
        for device in [backDevice, frontDevice].compactMap({ $0 }) {
            let observation = device.observe(
                \.systemPressureState, options: [.new]
            ) { [weak self] device, _ in
                let state = device.systemPressureState
                self?.sessionQueue.async { [weak self] in
                    self?.handleSystemPressureOnSessionQueue(state, device: device)
                }
            }
            systemPressureObservations.append(observation)
        }
    }

    /// Must run on `sessionQueue`.
    private func handleSystemPressureOnSessionQueue(
        _ state: AVCaptureDevice.SystemPressureState,
        device: AVCaptureDevice
    ) {
        switch state.level {
        case .serious, .critical:
            if reduceFrameRate(of: device, floorFps: 15) {
                sendInfo(
                    "Reduced frame rate under system pressure "
                        + "(\(state.level.rawValue))"
                )
            }
        case .shutdown:
            previewIntended = false
            // Finalize an in-flight recording FIRST: stopping the session
            // with the writers still open would strand isRecording=true and
            // never deliver videoFileReady — and the already-written
            // footage is exactly what the user wants from a thermal kill.
            // Same sessionQueue confinement as a manual stop.
            if isRecording {
                stopRecordingOnSessionQueue()
            }
            if multiCamSession.isRunning {
                multiCamSession.stopRunning()
            }
            sendError(
                message: "Capture stopped: system pressure reached shutdown level",
                code: "camera_pressure_shutdown"
            )
        default:
            break
        }
    }

    /// Wires one camera into the multi-cam graph with explicit connections,
    /// the way Apple's AVMultiCamPiP sample does: the input and outputs are
    /// added with the no-connections variants and an `AVCaptureConnection` is
    /// built per output from the camera's video port. Implicit connection
    /// formation is unreliable with two video inputs on a multi-cam session
    /// (it can cross-wire or silently skip outputs), so every wiring failure
    /// here is surfaced as an error event instead of being skipped.
    ///
    /// The Flutter textures are fed from the video data outputs (there is no
    /// `AVCaptureVideoPreviewLayer`), so no preview connections are needed.
    private func configureCamera(
        device: AVCaptureDevice,
        cameraId: String,
        session: AVCaptureMultiCamSession,
        videoOutput: AVCaptureVideoDataOutput,
        photoOutput: AVCapturePhotoOutput,
        queue: DispatchQueue
    ) {
        guard let input = try? AVCaptureDeviceInput(device: device) else {
            sendError(
                message: "Failed to create camera input for \(cameraId)",
                code: "CAMERA_INPUT_FAILED",
                cameraId: cameraId
            )
            return
        }
        guard session.canAddInput(input) else {
            sendError(
                message: "Cannot add camera input for \(cameraId) to multi-cam session",
                code: "CAMERA_INPUT_REJECTED",
                cameraId: cameraId
            )
            return
        }
        session.addInputWithNoConnections(input)

        // Pick the multi-cam format before wiring connections so the cost
        // budget check after commit sees the intended configuration.
        applyMultiCamFormat(to: device, cameraId: cameraId)

        guard let videoPort = input.ports(
            for: .video,
            sourceDeviceType: device.deviceType,
            sourceDevicePosition: device.position
        ).first else {
            sendError(
                message: "No video port found for \(cameraId)",
                code: "CAMERA_PORT_NOT_FOUND",
                cameraId: cameraId
            )
            return
        }

        // Video data output (feeds the Flutter texture, analysis, streaming
        // and the recording writers).
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(videoOutput) else {
            sendError(
                message: "Cannot add video output for \(cameraId)",
                code: "VIDEO_OUTPUT_REJECTED",
                cameraId: cameraId
            )
            return
        }
        session.addOutputWithNoConnections(videoOutput)

        let videoConnection = AVCaptureConnection(
            inputPorts: [videoPort], output: videoOutput
        )
        guard session.canAddConnection(videoConnection) else {
            sendError(
                message: "Cannot connect camera \(cameraId) to its video output",
                code: "VIDEO_CONNECTION_REJECTED",
                cameraId: cameraId
            )
            return
        }
        session.addConnection(videoConnection)
        // Handheld recordings without stabilization look visibly worse than
        // every stock camera app; .auto lets the system pick the best mode
        // the multi-cam format supports (possibly none under budget).
        if videoConnection.isVideoStabilizationSupported {
            videoConnection.preferredVideoStabilizationMode =
                preferredStabilization
        }
        if device.position == .front {
            // Mirror the front stream so recordings/streams match what users
            // expect from a selfie preview. Owning the connection (instead of
            // relying on implicit formation) is what makes this possible.
            if videoConnection.isVideoMirroringSupported {
                videoConnection.automaticallyAdjustsVideoMirroring = false
                videoConnection.isVideoMirrored = true
            }
            frontVideoConnection = videoConnection
        } else {
            backVideoConnection = videoConnection
        }

        // Photo output, wired from the same video port.
        guard session.canAddOutput(photoOutput) else {
            sendError(
                message: "Cannot add photo output for \(cameraId)",
                code: "PHOTO_OUTPUT_REJECTED",
                cameraId: cameraId
            )
            return
        }
        session.addOutputWithNoConnections(photoOutput)

        let photoConnection = AVCaptureConnection(
            inputPorts: [videoPort], output: photoOutput
        )
        guard session.canAddConnection(photoConnection) else {
            sendError(
                message: "Cannot connect camera \(cameraId) to its photo output",
                code: "PHOTO_CONNECTION_REJECTED",
                cameraId: cameraId
            )
            return
        }
        session.addConnection(photoConnection)
    }

    /// Picks the multi-cam format for [device]: among `isMultiCamSupported`
    /// formats that still cover the target resolution, the smallest one —
    /// preferring binned formats, which carry a lower hardware cost. Falls
    /// back to the largest multi-cam format when none covers the target.
    private func applyMultiCamFormat(to device: AVCaptureDevice, cameraId: String) {
        let candidates = device.formats.filter { $0.isMultiCamSupported }
        guard !candidates.isEmpty else { return }

        func area(_ format: AVCaptureDevice.Format) -> Int {
            let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return Int(dims.width) * Int(dims.height)
        }
        let covering = candidates.filter {
            let dims = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            return Int(dims.width) >= targetWidth && Int(dims.height) >= targetHeight
        }
        let pool = covering.isEmpty ? candidates : covering
        let pickSmallest = !covering.isEmpty
        let chosen = pool.min { a, b in
            if a.isVideoBinned != b.isVideoBinned { return a.isVideoBinned }
            return pickSmallest ? area(a) < area(b) : area(a) > area(b)
        }
        guard let format = chosen else { return }
        do {
            try device.lockForConfiguration()
            device.activeFormat = format
            device.unlockForConfiguration()
        } catch {
            sendError(
                message: "Failed to set camera format for \(cameraId): "
                    + error.localizedDescription,
                code: "FORMAT_CONFIG_FAILED",
                cameraId: cameraId
            )
        }
    }

    private func findDevice(position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera],
            mediaType: .video,
            position: position
        )
        return discoverySession.devices.first
    }

    /// Called from the back video queue (the timed auto-capture timer and
    /// the frame-interval counter in `captureOutput`); hops to
    /// `sessionQueue`, where every capture starts.
    private func captureAutoPhoto() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.capturePhoto(
                with: AVCapturePhotoSettings(),
                from: self.backPhotoOutput,
                cameraId: self.backCameraId,
                directory: nil,
                completion: nil
            )
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate & AVCaptureAudioDataOutputSampleBufferDelegate

extension DualCameraSession: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        if output == backVideoOutput {
            // One atomic snapshot of everything this frame needs: sessionQueue
            // swaps these references concurrently, and using them via the
            // snapshot (which retains them) instead of re-reading the fields
            // prevents torn loads and use-after-release.
            let (analyzer, streamer, writer) = withCaptureState {
                (_backFrameAnalyzer,
                 _frameStreamer,
                 _isRecording ? _backMediaWriter : nil)
            }
            if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                backTexture.updatePixelBuffer(pixelBuffer)
                // Thread-safe by contract (the official camera plugin calls
                // it from its capture queue too); the old per-frame
                // main-queue hop cost a block allocation + hop at up to
                // 2x60 Hz in dual mode.
                textureRegistry.textureFrameAvailable(backTextureId)

                // Frame analysis (runs on the back video queue)
                analyzer?.analyzeBGRAPixelBuffer(pixelBuffer)

                // Frame streaming (pass-through: works without analysis)
                streamer?.processBGRAPixelBuffer(pixelBuffer)
            }
            writer?.appendVideoBuffer(sampleBuffer)
            // Frame-interval auto-capture (counted on back camera)
            if frameIntervalCaptureDue() {
                captureAutoPhoto()
            }
        } else if output == frontVideoOutput {
            let (analyzer, streamer, writer) = withCaptureState {
                (_frontFrameAnalyzer,
                 _frontFrameStreamer,
                 _isRecording ? _frontMediaWriter : nil)
            }
            if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                frontTexture.updatePixelBuffer(pixelBuffer)
                textureRegistry.textureFrameAvailable(frontTextureId)

                // Frame analysis (runs on the front video queue)
                analyzer?.analyzeBGRAPixelBuffer(pixelBuffer)

                // Frame streaming (pass-through: works without analysis)
                streamer?.processBGRAPixelBuffer(pixelBuffer)
            }
            writer?.appendVideoBuffer(sampleBuffer)
        } else if output == audioDataOutput {
            // Audio routes to the back (primary) writer.
            let writer = withCaptureState {
                _isRecording ? _backMediaWriter : nil
            }
            writer?.appendAudioBuffer(sampleBuffer)
        }
    }
}
