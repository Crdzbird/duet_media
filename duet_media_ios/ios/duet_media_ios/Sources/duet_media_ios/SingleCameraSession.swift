@preconcurrency import Flutter
import AVFoundation
import Foundation

/// A single-camera capture session using `AVCaptureSession`.
final class SingleCameraSession: NSObject, CameraSessionProtocol {

    // MARK: - Properties

    private let captureSession = AVCaptureSession()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let audioDataOutput = AVCaptureAudioDataOutput()
    private let photoOutput = AVCapturePhotoOutput()

    /// Dedicated serial queue for ALL AVCaptureSession configuration and
    /// start/stop. Apple requires session mutation to be serialized; confining
    /// it here keeps it off the main thread and off the capture queues.
    private let sessionQueue = DispatchQueue(label: "com.duetMedia.singleCamera.session")
    private let videoQueue = DispatchQueue(label: "com.duetMedia.singleCamera.video")
    private let audioQueue = DispatchQueue(label: "com.duetMedia.singleCamera.audio")

    private let cameraTexture: FlutterCameraTexture
    private let textureId: Int64
    private nonisolated(unsafe) let textureRegistry: FlutterTextureRegistry
    private let flutterApi: DuetMediaFlutterApi
    // Mutable so switchCamera can retarget the session in place;
    // sessionQueue-confined like the rest of the configuration state.
    private var cameraId: String

    /// Guards every field `captureOutput` reads per frame on the video/audio
    /// capture queues while `sessionQueue` mutates it: the recording flag and
    /// writer, the frame analyzer, the frame streamer, and the frame-interval
    /// auto-capture counters. Without it a reference swap on sessionQueue
    /// races the capture-queue read — a torn ARC load can over-release and
    /// crash. Held only for pointer-sized loads/stores, never across calls
    /// into the guarded objects.
    private let captureStateLock = NSLock()

    private func withCaptureState<T>(_ body: () -> T) -> T {
        captureStateLock.lock()
        defer { captureStateLock.unlock() }
        return body()
    }

    // Recording state: written on sessionQueue, read per-frame in
    // `captureOutput` — all access goes through the capture-state lock.
    private var _mediaWriter: MediaFileWriter?
    private var _isRecording = false
    private var mediaWriter: MediaFileWriter? {
        get { withCaptureState { _mediaWriter } }
        set { withCaptureState { _mediaWriter = newValue } }
    }
    private var isRecording: Bool {
        get { withCaptureState { _isRecording } }
        set { withCaptureState { _isRecording = newValue } }
    }

    /// The capture device backing this session, resolved during
    /// configuration. Confined to `sessionQueue` (set in
    /// `configureCaptureSession`, read by the camera controls).
    private var videoDevice: AVCaptureDevice?

    // Init-config knobs (F1.5/F1.6), applied wherever the format and
    // connections are (re)configured.
    private let targetFps: Int?
    private let preferredStabilization: AVCaptureVideoStabilizationMode

    /// Last torch state explicitly set via `setTorch`, confined to
    /// `sessionQueue`. AVCaptureDevice turns the torch off whenever the
    /// session stops or the active format changes, so it is re-applied after
    /// every restart this session controls (preview start, interruption
    /// recovery, media-services reset).
    private var storedTorchEnabled: Bool?

    // Auto-capture. The timer is sessionQueue-confined; the frame-interval
    // fields are advanced per-frame in `captureOutput`, so they live under
    // the capture-state lock (see `frameIntervalCaptureDue`).
    private var autoCaptureTimer: DispatchSourceTimer?
    private var _autoCaptureFrameCounter: Int = 0
    private var _autoCaptureFrameInterval: Int?

    /// Pending switchCamera completion, resolved by the first video frame
    /// delivered AFTER the input swap — resolving at commit time would let
    /// the UI flip its mirror/rotation transform while the texture still
    /// shows the old camera's last frame (a split-second upside-down
    /// flash: the sensors differ by 180°). Armed on sessionQueue, consumed
    /// on the video capture queue — hence the capture-state lock.
    private var _pendingSwitchCompletion: ((Result<Void, Error>) -> Void)?

    /// In-flight photo captures keyed by their settings' uniqueID.
    /// `AVCapturePhotoOutput` does not retain capture delegates, so each
    /// capture's `PhotoCaptureDelegate` is kept alive here until its final
    /// callback. Entries are added on `sessionQueue` (every capture starts
    /// there, see `capturePhoto`) and removed on the photo output's delegate
    /// queue, hence the lock.
    private let photoDelegatesLock = NSLock()
    private var photoDelegates: [Int64: PhotoCaptureDelegate] = [:]

    // Frame analysis: written on sessionQueue, read per-frame in
    // `captureOutput` — all access goes through the capture-state lock.
    private var _frameAnalyzer: FrameAnalyzer?
    private var frameAnalyzer: FrameAnalyzer? {
        get { withCaptureState { _frameAnalyzer } }
        set { withCaptureState { _frameAnalyzer = newValue } }
    }

    // Detection-triggered recording, all state confined to sessionQueue.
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
    /// Session-level gate for detection auto-photos, accessed only on
    /// sessionQueue. Used only when the action config sets photoIntervalMs;
    /// otherwise every debounced detection event captures (default behavior).
    private var lastAutoPhotoNs: UInt64 = 0

    // Frame streaming (manual or detection-triggered). The auto-stop item is
    // sessionQueue-confined; the streamer reference is read per-frame in
    // `captureOutput`, so its access goes through the capture-state lock.
    private var _frameStreamer: FrameStreamer?
    private var frameStreamer: FrameStreamer? {
        get { withCaptureState { _frameStreamer } }
        set { withCaptureState { _frameStreamer = newValue } }
    }
    private var streamAutoStopWorkItem: DispatchWorkItem?

    /// Default auto-stop window for detection-triggered streaming when no
    /// stream config is provided.
    private static let defaultDetectionStreamDurationMs: Int64 = 10_000

    // Resolution
    private let targetWidth: Int
    private let targetHeight: Int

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

    // MARK: - Init

    init(
        cameraId: String,
        cameraTexture: FlutterCameraTexture,
        textureId: Int64,
        textureRegistry: FlutterTextureRegistry,
        flutterApi: DuetMediaFlutterApi,
        width: Int,
        height: Int,
        targetFps: Int? = nil,
        stabilization: String? = nil
    ) {
        self.cameraId = cameraId
        self.cameraTexture = cameraTexture
        self.textureId = textureId
        self.textureRegistry = textureRegistry
        self.flutterApi = flutterApi
        self.targetWidth = width
        self.targetHeight = height
        self.targetFps = targetFps
        self.preferredStabilization = stabilizationMode(from: stabilization)
        super.init()
        registerSessionObservers()
        // Configure on the session queue so configuration is serialized with
        // the start/stop calls that follow (they share this queue).
        sessionQueue.async { [weak self] in
            self?.configureCaptureSession()
        }
    }

    // MARK: - CameraSessionProtocol

    func startPreview() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.previewIntended = true
            if !self.captureSession.isRunning {
                self.captureSession.startRunning()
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
        let fileName = "duet_\(cameraId)_\(Int(Date().timeIntervalSince1970 * 1000)).mp4"
        let fileURL = URL(fileURLWithPath: dir).appendingPathComponent(fileName)

        let writer = MediaFileWriter()
        do {
            // Upright rotation computed at recording start from the display
            // rotation the plugin tracks (see uprightRotationDegrees).
            try writer.startWriting(
                to: fileURL,
                width: targetWidth,
                height: targetHeight,
                bitrate: videoBitrate,
                rotationDegrees: Int(uprightRotationDegrees(
                    lensDirection: lensDirection,
                    displayRotationDegrees: displayRotationDegrees
                )),
                includeAudio: MediaFileWriter.recordsAudio(
                    audioEnabled: audioEnabled, timelapseSpeed: timelapseSpeed
                ),
                videoCodec: videoCodec,
                timelapseSpeed: timelapseSpeed,
                frameRate: targetFps
            )
            mediaWriter = writer
            isRecording = true
            sendStateChanged("recording")
            // Manual max-duration auto-stop. It shares the single work-item
            // slot with the detection auto-stop — safe because only one
            // recording (manual or detection) runs at a time. The stop goes
            // through the normal stopRecording path so videoFileReady fires.
            if let maxMs = maxDurationMs {
                scheduleRecordingAutoStopOnSessionQueue(
                    at: .now() + .milliseconds(Int(maxMs))
                )
            }
        } catch {
            sendError(
                message: "Failed to start recording: \(error.localizedDescription)",
                code: "RECORDING_START_FAILED",
                cameraId: cameraId
            )
        }
    }

    func pauseRecording() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.isRecording else { return }
            self.mediaWriter?.pause()
            self.sendStateChanged("paused")
        }
    }

    func resumeRecording() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.isRecording else { return }
            self.mediaWriter?.resume()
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
        let camId = cameraId
        let api = flutterApi
        mediaWriter?.finishWriting { url, hasAudio, error in
            Self.sendStateChangedViaApi(api, state: "previewing")
            if let url = url {
                Self.sendCaptureEventViaApi(api, event: ApiCaptureEvent(
                    type: "videoFileReady",
                    filePath: url.path,
                    cameraId: camId,
                    // Poster frame (F3.5); the writer completion runs off
                    // the capture path, so the generator work is free.
                    thumbnailPath: generateVideoThumbnail(for: url),
                    hasAudio: hasAudio
                ))
            } else {
                // The writer failed: no videoFileReady (there is no playable
                // file) — tell Dart why instead of finishing silently.
                Self.sendCaptureEventViaApi(api, event: ApiCaptureEvent(
                    type: "error",
                    cameraId: camId,
                    message: "Recording failed: "
                        + (error?.localizedDescription ?? "unknown writer error"),
                    code: "recording_failed"
                ))
            }
        }
        mediaWriter = nil
    }

    func stopPreview() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.previewIntended = false
            if self.captureSession.isRunning {
                self.captureSession.stopRunning()
                self.sendStateChanged("initialized")
            }
        }
    }

    func perfStats() -> [ApiCameraPerfStats] {
        frameAnalyzer.map { [$0.perfStats()] } ?? []
    }

    func switchCamera(
        to cameraId: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self = self else {
                completion(.failure(PigeonError(
                    code: "no_camera", message: "Session released",
                    details: nil)))
                return
            }
            if self.isRecording {
                completion(.failure(PigeonError(
                    code: "unsupported",
                    message: "Cannot switch cameras while recording",
                    details: nil)))
                return
            }
            if cameraId == self.cameraId {
                completion(.success(()))
                return
            }
            guard let newDevice = self.cameraDevice(for: cameraId),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice)
            else {
                completion(.failure(PigeonError(
                    code: "CAMERA_NOT_FOUND",
                    message: "Camera device not found for id: \(cameraId)",
                    details: nil)))
                return
            }

            // Lens-specific consumers stop: analysis results are stamped
            // with the old lens/camera id and streamed frames are tagged
            // with it. (Both already run on sessionQueue here.)
            self.stopFrameAnalysisOnSessionQueue()
            self.stopStreamerOnSessionQueue()

            // Swap only the video input inside one configuration block —
            // outputs, connections to the texture, and the audio input all
            // survive, so the preview continues without re-initialization.
            self.captureSession.beginConfiguration()
            for input in self.captureSession.inputs {
                if let deviceInput = input as? AVCaptureDeviceInput,
                   deviceInput.device.hasMediaType(.video) {
                    self.captureSession.removeInput(deviceInput)
                }
            }
            if self.captureSession.canAddInput(newInput) {
                self.captureSession.addInput(newInput)
            }
            self.cameraId = cameraId
            self.videoDevice = newDevice
            // The video connection re-forms for the new input: re-assert
            // the lens-appropriate mirroring and stabilization.
            if let connection = self.videoDataOutput.connection(with: .video) {
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = newDevice.position == .front
                }
                if connection.isVideoStabilizationSupported {
                    connection.preferredVideoStabilizationMode =
                        preferredStabilization
                }
            }
            self.captureSession.commitConfiguration()

            // Torch is a per-device setting: re-apply the stored preference
            // (a no-op when the new camera has no torch).
            self.reapplyStoredTorchOnSessionQueue()

            if self.captureSession.isRunning {
                // Resolve only once the new camera's frames flow (first
                // captureOutput after the swap) so callers can swap their
                // mirror/rotation transform on completion without ever
                // transforming a stale old-camera frame.
                self.withCaptureState { self._pendingSwitchCompletion = completion }
                self.sessionQueue.asyncAfter(
                    deadline: .now() + .seconds(4)
                ) { [weak self] in
                    guard let self = self else { return }
                    let pending = self.withCaptureState {
                        () -> ((Result<Void, Error>) -> Void)? in
                        let p = self._pendingSwitchCompletion
                        self._pendingSwitchCompletion = nil
                        return p
                    }
                    pending?(.failure(PigeonError(
                        code: "session_error",
                        message: "Camera switch timed out",
                        details: nil)))
                }
            } else {
                // Not running: no frames will flow — resolve now.
                completion(.success(()))
            }
        }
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
            // Same settings helper as detection photos: an explicit quality
            // requests JPEG at quality/100; nil keeps the platform defaults.
            let settings = detectionPhotoSettings(
                for: self.photoOutput, jpegQuality: jpegQuality
            )
            applyFlashMode(flashMode, to: settings, output: self.photoOutput)
            self.capturePhoto(
                with: settings, directory: nil, completion: completion
            )
        }
    }

    /// Must run on `sessionQueue`. Whether `photoOutput` can take a capture
    /// right now: it is attached to the session and has a video connection
    /// that is enabled and active. `AVCapturePhotoOutput.capturePhoto` raises
    /// an Objective-C exception (a crash, not a throw) when that does not
    /// hold, which is the case after `configureCaptureSession` returned early
    /// or a camera switch left the session without a video input.
    private func photoOutputIsReadyOnSessionQueue() -> Bool {
        guard captureSession.outputs.contains(where: { $0 === photoOutput }),
              let connection = photoOutput.connection(with: .video)
        else { return false }
        return connection.isEnabled && connection.isActive
    }

    /// Must run on `sessionQueue`, so a capture can never land inside a
    /// begin/commitConfiguration pair or between the input removal and the
    /// input add of `switchCamera`. Starts one photo capture with its own
    /// `PhotoCaptureDelegate`, retained in `photoDelegates` until the
    /// capture's final callback (the output does not retain delegates).
    /// Concurrent captures from different triggers each keep their own
    /// directory and completion.
    ///
    /// A nil [completion] means an auto/detection capture: the result is
    /// delivered as a `photoCaptured` or error capture event instead.
    ///
    /// When the photo output is not ready (see
    /// `photoOutputIsReadyOnSessionQueue`) no capture is started and the
    /// failure is reported once with the `PHOTO_CAPTURE_FAILED` code: through
    /// [completion] when there is one, as an error capture event otherwise.
    private func capturePhoto(
        with settings: AVCapturePhotoSettings,
        directory: String?,
        completion: ((Result<String, Error>) -> Void)?
    ) {
        let camId = cameraId
        guard photoOutputIsReadyOnSessionQueue() else {
            let message = "Photo capture unavailable: camera \(camId) has "
                + "no active video connection"
            if let completion = completion {
                completion(.failure(PigeonError(
                    code: "PHOTO_CAPTURE_FAILED",
                    message: message,
                    details: nil)))
            } else {
                sendError(
                    message: message,
                    code: "PHOTO_CAPTURE_FAILED",
                    cameraId: camId
                )
            }
            return
        }
        let delegate = PhotoCaptureDelegate(
            uniqueID: settings.uniqueID,
            cameraId: camId,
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
                        cameraId: camId
                    )
                    DispatchQueue.main.async { [weak self] in
                        self?.flutterApi.onCaptureEvent(event: event) { _ in }
                    }
                case .failure(let error):
                    self.sendError(
                        message: error.localizedDescription,
                        code: "PHOTO_CAPTURE_FAILED",
                        cameraId: camId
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
            let timer = DispatchSource.makeTimerSource(queue: videoQueue)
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

    /// Called per frame from `captureOutput`: advances the frame-interval
    /// counter and reports whether an auto photo is due. One lock scope, so a
    /// concurrent start/stopAutoCapture reset can never interleave
    /// mid-update.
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
            guard let analyzer = self?.frameAnalyzer else {
                completion(.failure(PigeonError(
                    code: "no_analysis",
                    message: "setDetectionModel requires active frame analysis",
                    details: nil
                )))
                return
            }
            analyzer.setModel(path: modelPath) { loaded, error in
                completion(loaded
                    ? .success(())
                    : .failure(PigeonError(
                        code: "model_load_failed",
                        message: error,
                        details: nil
                    )))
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
        // Honor the camera target: when this session's lens is not selected,
        // analysis stays off. Manual frame streaming is independent of the
        // analyzer and keeps working either way.
        guard analysisTargets(lensDirection, camera: config.camera ?? .back) else {
            return
        }
        // Fresh analysis, fresh photo cadence gate.
        lastAutoPhotoNs = 0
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
            self.handleDetectionEvent(actions: actions, stream: stream)
        }
        // Surface analyzer load-time errors (e.g. a failed model load) to
        // Dart as capture error events. Wired before configure() so the
        // load attempt inside it is already covered.
        analyzer.onAnalyzerError = { [weak self] code, message in
            guard let self = self else { return }
            self.sendError(message: message, code: code, cameraId: self.cameraId)
        }
        analyzer.configure(config: config)
        frameAnalyzer = analyzer
    }

    func setAnalysisSuspended(_ suspended: Bool) {
        frameAnalyzer?.suspended = suspended
    }

    func stopFrameAnalysis() {
        sessionQueue.async { [weak self] in
            self?.stopFrameAnalysisOnSessionQueue()
        }
    }

    /// Must run on `sessionQueue`. Stops frame analysis. A detection-started
    /// recording loses its extension source (and its auto-stop scheduler)
    /// when the analyzer goes away, so the pending auto-stop is cancelled and
    /// the recording is stopped through the normal stopRecording path —
    /// videoFileReady events still fire. A manually-started recording is left
    /// running.
    private func stopFrameAnalysisOnSessionQueue() {
        frameAnalyzer?.stop()
        frameAnalyzer = nil
        finishDetectionRecordingOnSessionQueue()
    }

    func startStreaming(config: ApiStreamConfig) {
        // Honor the manual camera target: a single session owns exactly one
        // lens, so a mismatching target (`.both` always matches) cannot be
        // served — report it instead of silently streaming the wrong camera.
        guard analysisTargets(lensDirection, camera: config.camera ?? .back) else {
            sendError(
                message: "Requested stream camera is not the active camera "
                    + "(\(cameraId)) of this single-camera session",
                code: "stream_camera_unavailable",
                cameraId: cameraId
            )
            return
        }
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            // Manual start replaces any active stream; durationMs nil means
            // stream until stopStreaming().
            self.startStreamerOnSessionQueue(
                config: config,
                durationMs: config.durationMs
            )
        }
    }

    func stopStreaming() {
        sessionQueue.async { [weak self] in
            self?.stopStreamerOnSessionQueue()
        }
    }

    func releaseSession() {
        NotificationCenter.default.removeObserver(self)
        // Tear down synchronously (and on sessionQueue, serialized with every
        // other state mutation) so the session is fully stopped before the
        // coordinator unregisters the texture (no late frames into a dead
        // id). An active recording is cancelled, not finalized: release is
        // teardown, so no videoFileReady fires.
        sessionQueue.sync {
            previewIntended = false
            let pendingSwitch = withCaptureState {
                () -> ((Result<Void, Error>) -> Void)? in
                let pending = _pendingSwitchCompletion
                _pendingSwitchCompletion = nil
                return pending
            }
            pendingSwitch?(.failure(PigeonError(
                code: "session_error", message: "Session released",
                details: nil)))
            stopAutoCaptureOnSessionQueue()
            cancelRecordingAutoStopOnSessionQueue()
            if isRecording {
                isRecording = false
                mediaWriter?.cancelWriting()
                mediaWriter = nil
            }
            frameAnalyzer?.stop()
            frameAnalyzer = nil
            stopStreamerOnSessionQueue()
            if captureSession.isRunning {
                captureSession.stopRunning()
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
                if case .success = result { self.storedTorchEnabled = enabled }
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
                    self.sensorPointOnSessionQueue(x: x, y: y), to: device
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
                    self.sensorPointOnSessionQueue(x: x, y: y), to: device
                )
            })
        }
    }

    /// Must run on `sessionQueue`. Resolves the control target, failing when
    /// [requestedId] names a camera other than this session's (nil matches).
    private func controlDeviceOnSessionQueue(
        _ requestedId: String?
    ) -> Result<AVCaptureDevice, Error> {
        if let id = requestedId, id != cameraId {
            return .failure(PigeonError(
                code: "camera_not_found",
                message: "Camera \(id) is not the active camera "
                    + "(\(cameraId)) of this single-camera session",
                details: nil
            ))
        }
        guard let device = videoDevice else {
            return .failure(PigeonError(
                code: "camera_not_ready",
                message: "Camera device is not configured",
                details: nil
            ))
        }
        return .success(device)
    }

    /// Must run on `sessionQueue` (reads the output connection's mirroring).
    /// Maps nullable upright-preview coordinates into AVFoundation's
    /// landscape sensor point-of-interest space (nil in → nil out = reset).
    /// See `sensorPointOfInterest` for the transform derivation.
    private func sensorPointOnSessionQueue(x: Double?, y: Double?) -> CGPoint? {
        guard let x = x, let y = y else { return nil }
        return sensorPointOfInterest(
            normalizedX: x,
            normalizedY: y,
            lensDirection: lensDirection,
            displayRotationDegrees: displayRotationDegrees,
            isMirrored: videoDataOutput.connection(with: .video)?
                .isVideoMirrored ?? false
        )
    }

    /// Must run on `sessionQueue`. Re-applies the last explicit torch state
    /// after a restart (AVCaptureDevice resets the torch to off when the
    /// session stops or the format changes). Best effort: losing the torch
    /// across an interruption is not worth an error event.
    private func reapplyStoredTorchOnSessionQueue() {
        guard let enabled = storedTorchEnabled,
              let device = videoDevice else { return }
        let mode: AVCaptureDevice.TorchMode = enabled ? .on : .off
        guard device.hasTorch, device.isTorchModeSupported(mode) else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = mode
            device.unlockForConfiguration()
        } catch {}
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
            object: captureSession
        )
        center.addObserver(
            self,
            selector: #selector(sessionInterruptionEnded(_:)),
            name: .AVCaptureSessionInterruptionEnded,
            object: captureSession
        )
        center.addObserver(
            self,
            selector: #selector(sessionRuntimeError(_:)),
            name: .AVCaptureSessionRuntimeError,
            object: captureSession
        )
    }

    @objc private func sessionWasInterrupted(_ notification: Notification) {
        let reason = (notification.userInfo?[AVCaptureSessionInterruptionReasonKey]
            as? NSNumber)
            .flatMap { AVCaptureSession.InterruptionReason(rawValue: $0.intValue) }
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.sendError(
                message: "Capture session interrupted: "
                    + describeInterruptionReason(reason),
                code: "camera_interrupted",
                cameraId: self.cameraId,
                reason: interruptionLossReason(reason)
            )
        }
    }

    @objc private func sessionInterruptionEnded(_ notification: Notification) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.sendCameraAvailable(self.cameraId)
            guard self.previewIntended, !self.captureSession.isRunning else { return }
            self.captureSession.startRunning()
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
                if self.previewIntended, !self.captureSession.isRunning {
                    self.captureSession.startRunning()
                    self.reapplyStoredTorchOnSessionQueue()
                    self.sendStateChanged("previewing")
                }
            } else {
                self.sendError(
                    message: "Camera runtime error: "
                        + (error?.localizedDescription ?? "unknown"),
                    code: "camera_runtime_error",
                    cameraId: self.cameraId,
                    reason: runtimeErrorLossReason(error)
                )
            }
        }
    }

    // MARK: - Detection Actions

    /// Executes every enabled detection action. Called from the analyzer's
    /// debounced event callback (video queue); recording state mutation hops
    /// to the session queue.
    private func handleDetectionEvent(
        actions: ApiDetectionActionConfig, stream: ApiStreamConfig?
    ) {
        if actions.takePhoto == true {
            // An explicit photoIntervalMs adds a minimum-interval gate on the
            // session queue; without it every debounced event captures (the
            // historical one-photo-per-event behavior).
            if let intervalMs = actions.photoIntervalMs {
                let directory = actions.photoOutputDirectory
                let jpegQuality = actions.photoJpegQuality
                sessionQueue.async { [weak self] in
                    guard let self = self else { return }
                    let now = DispatchTime.now().uptimeNanoseconds
                    let windowNs = UInt64(intervalMs) * 1_000_000
                    guard now &- self.lastAutoPhotoNs >= windowNs else { return }
                    self.lastAutoPhotoNs = now
                    self.captureDetectionPhoto(
                        directory: directory, jpegQuality: jpegQuality
                    )
                }
            } else {
                let directory = actions.photoOutputDirectory
                let jpegQuality = actions.photoJpegQuality
                sessionQueue.async { [weak self] in
                    self?.captureDetectionPhoto(
                        directory: directory, jpegQuality: jpegQuality
                    )
                }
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
            handleDetectionTriggeredStreaming(stream: stream)
        }
    }

    /// Must run on `sessionQueue` (it starts a capture, see `capturePhoto`).
    /// Captures a detection-triggered photo through the auto-capture path so
    /// a `photoCaptured` event reaches Dart. [directory] overrides the
    /// platform temp dir for this capture (created on demand; nil — or a
    /// directory that cannot be created — keeps the default). [jpegQuality]
    /// (1–100) requests an explicit JPEG quality; nil — or an output without
    /// JPEG support — keeps the platform-default settings.
    private func captureDetectionPhoto(directory: String?, jpegQuality: Int64?) {
        let settings = detectionPhotoSettings(
            for: photoOutput, jpegQuality: jpegQuality
        )
        capturePhoto(
            with: settings,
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
    /// extensions never schedule past it. [videoBitrate] is applied to the
    /// recording's encoder. Both are read only when the recording starts.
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
    /// goes through the normal stopRecording path so videoFileReady fires.
    /// A nil [afterMs] with no cap records until stopRecording(); a nil
    /// [afterMs] with a cap set schedules the cap directly.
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
    /// callback (video queue); state mutation hops to the session queue.
    ///
    /// A nil [stream] config uses defaults with a 10s auto-stop window; an
    /// explicit config with nil durationMs streams until stopStreaming().
    /// Each debounced detection extends the auto-stop window.
    private func handleDetectionTriggeredStreaming(stream: ApiStreamConfig?) {
        let config = stream ?? ApiStreamConfig()
        let durationMs: Int64? = stream == nil
            ? Self.defaultDetectionStreamDurationMs
            : stream?.durationMs
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.frameStreamer == nil {
                self.startStreamerOnSessionQueue(
                    config: config,
                    durationMs: durationMs
                )
            } else {
                // Already streaming: just extend the auto-stop window.
                self.scheduleStreamAutoStopOnSessionQueue(afterMs: durationMs)
            }
        }
    }

    /// Must run on `sessionQueue`. Replaces any active streamer.
    private func startStreamerOnSessionQueue(
        config: ApiStreamConfig,
        durationMs: Int64?
    ) {
        stopStreamerOnSessionQueue()
        // Send the upright rotation Dart should apply to each frame — the
        // same semantic Android uses (it sends the sensor orientation).
        let streamer = FrameStreamer(
            flutterApi: flutterApi,
            cameraId: cameraId,
            rotationDegrees: uprightRotationDegrees(
                lensDirection: lensDirection,
                displayRotationDegrees: displayRotationDegrees
            )
        )
        streamer.configure(config: config)
        frameStreamer = streamer
        scheduleStreamAutoStopOnSessionQueue(afterMs: durationMs)
    }

    /// Must run on `sessionQueue`.
    private func stopStreamerOnSessionQueue() {
        streamAutoStopWorkItem?.cancel()
        streamAutoStopWorkItem = nil
        frameStreamer?.stop()
        frameStreamer = nil
    }

    /// Must run on `sessionQueue`. Cancels any pending auto-stop and, when
    /// [afterMs] is non-nil, schedules a new one.
    private func scheduleStreamAutoStopOnSessionQueue(afterMs: Int64?) {
        streamAutoStopWorkItem?.cancel()
        streamAutoStopWorkItem = nil
        guard let ms = afterMs else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.stopStreamerOnSessionQueue()
        }
        streamAutoStopWorkItem = item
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

    /// Static helper for use inside closures that capture the api but not self.
    private static func sendStateChangedViaApi(_ api: DuetMediaFlutterApi, state: String) {
        let event = ApiCaptureEvent(type: "stateChanged", stateName: state)
        DispatchQueue.main.async {
            api.onCaptureEvent(event: event) { _ in }
        }
    }

    private static func sendCaptureEventViaApi(_ api: DuetMediaFlutterApi, event: ApiCaptureEvent) {
        DispatchQueue.main.async {
            api.onCaptureEvent(event: event) { _ in }
        }
    }

    // MARK: - Private

    private func configureCaptureSession() {
        captureSession.beginConfiguration()
        // Assigning an unsupported preset raises NSInvalidArgumentException
        // (a crash, not a throw) — e.g. uhd2160 on hardware without the 4K
        // preset. Fall back rather than crash inside configuration.
        let preset = sessionPresetForResolution()
        if captureSession.canSetSessionPreset(preset) {
            captureSession.sessionPreset = preset
        } else if captureSession.canSetSessionPreset(.high) {
            captureSession.sessionPreset = .high
        }

        // Video input
        guard let videoDevice = cameraDevice(for: cameraId),
              let videoInput = try? AVCaptureDeviceInput(device: videoDevice)
        else {
            self.videoDevice = nil
            captureSession.commitConfiguration()
            sendError(
                message: "Camera device not found for id: \(cameraId)",
                code: "CAMERA_NOT_FOUND",
                cameraId: cameraId
            )
            return
        }
        self.videoDevice = videoDevice

        if captureSession.canAddInput(videoInput) {
            captureSession.addInput(videoInput)
        }

        // Audio input
        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice) {
            if captureSession.canAddInput(audioInput) {
                captureSession.addInput(audioInput)
            }
        }

        // Video data output (for texture frames)
        videoDataOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ]
        videoDataOutput.alwaysDiscardsLateVideoFrames = true
        videoDataOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if captureSession.canAddOutput(videoDataOutput) {
            captureSession.addOutput(videoDataOutput)
            if let connection = videoDataOutput.connection(with: .video) {
                // Mirror the front stream so recordings/streams match what
                // users expect from a selfie preview.
                if lensDirection == .front, connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = true
                }
                // Handheld recordings without stabilization look visibly
                // worse than every stock camera app; .auto lets the system
                // pick the best mode the active format supports.
                if connection.isVideoStabilizationSupported {
                    connection.preferredVideoStabilizationMode =
                        preferredStabilization
                }
            }
        }

        // Audio data output (for recording)
        audioDataOutput.setSampleBufferDelegate(self, queue: audioQueue)
        if captureSession.canAddOutput(audioDataOutput) {
            captureSession.addOutput(audioDataOutput)
        }

        // Photo output
        if captureSession.canAddOutput(photoOutput) {
            captureSession.addOutput(photoOutput)
        }

        captureSession.commitConfiguration()

        // Pin the configured fps (F1.5) once the format is committed.
        applyTargetFps(to: videoDevice)
    }

    /// Sets the device's min/max frame durations to the configured fps
    /// when the active format supports it (F1.5). No-op otherwise — the
    /// session keeps AVFoundation's default adaptive cadence.
    private func applyTargetFps(to device: AVCaptureDevice) {
        guard let fps = targetFps, fps > 0 else { return }
        let supported = device.activeFormat.videoSupportedFrameRateRanges
            .contains { Int(($0.minFrameRate).rounded(.down)) <= fps
                && fps <= Int(($0.maxFrameRate).rounded(.up)) }
        guard supported else { return }
        let duration = CMTime(value: 1, timescale: CMTimeScale(fps))
        do {
            try device.lockForConfiguration()
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
        } catch {
            // fps pinning is best-effort.
        }
    }

    /// Lens of this session's camera, derived the same way
    /// `cameraDevice(for:)` resolves the device position.
    private var lensDirection: ApiLensDirection {
        cameraId.contains("front") ? .front : .back
    }

    /// Whether the configured detection target [camera] selects [lens].
    private func analysisTargets(
        _ lens: ApiLensDirection, camera: ApiDetectionCamera
    ) -> Bool {
        switch camera {
        case .both: return true
        case .front: return lens == .front
        case .back: return lens == .back
        }
    }

    private func cameraDevice(for id: String) -> AVCaptureDevice? {
        let position: AVCaptureDevice.Position = id.contains("front") ? .front : .back
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera],
            mediaType: .video,
            position: position
        )
        return discoverySession.devices.first
    }

    private func sessionPresetForResolution() -> AVCaptureSession.Preset {
        if targetHeight >= 2160 {
            return .hd4K3840x2160
        } else if targetHeight >= 1080 {
            return .hd1920x1080
        } else if targetHeight >= 720 {
            return .hd1280x720
        } else {
            return .vga640x480
        }
    }

    /// Called from the video queue (the timed auto-capture timer and the
    /// frame-interval counter in `captureOutput`); hops to `sessionQueue`,
    /// where every capture starts.
    private func captureAutoPhoto() {
        sessionQueue.async { [weak self] in
            self?.capturePhoto(
                with: AVCapturePhotoSettings(),
                directory: nil,
                completion: nil
            )
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate & AVCaptureAudioDataOutputSampleBufferDelegate

extension SingleCameraSession: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        if output == videoDataOutput {
            // One atomic snapshot of everything this frame needs: sessionQueue
            // swaps these references concurrently, and using them via the
            // snapshot (which retains them) instead of re-reading the fields
            // prevents torn loads and use-after-release.
            let (analyzer, streamer, writer) = withCaptureState {
                (_frameAnalyzer,
                 _frameStreamer,
                 _isRecording ? _mediaWriter : nil)
            }
            // Update Flutter texture
            if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                cameraTexture.updatePixelBuffer(pixelBuffer)
                // Thread-safe by contract (the official camera plugin calls
                // it from its capture queue too); the old per-frame
                // main-queue hop allocated a block per frame and competed
                // with UI work at up to 60 Hz.
                textureRegistry.textureFrameAvailable(textureId)

                // A pending camera switch resolves on the first frame the
                // NEW camera delivers into the texture (the plugin hops the
                // Pigeon reply to the platform thread).
                let pendingSwitch = withCaptureState {
                    () -> ((Result<Void, Error>) -> Void)? in
                    let pending = _pendingSwitchCompletion
                    _pendingSwitchCompletion = nil
                    return pending
                }
                pendingSwitch?(.success(()))

                // Frame analysis (runs on the video queue)
                analyzer?.analyzeBGRAPixelBuffer(pixelBuffer)

                // Frame streaming (pass-through: works without analysis)
                streamer?.processBGRAPixelBuffer(pixelBuffer)
            }

            // Write to file if recording
            writer?.appendVideoBuffer(sampleBuffer)

            // Frame-interval auto-capture
            if frameIntervalCaptureDue() {
                captureAutoPhoto()
            }
        } else if output == audioDataOutput {
            let writer = withCaptureState {
                _isRecording ? _mediaWriter : nil
            }
            writer?.appendAudioBuffer(sampleBuffer)
        }
    }
}
