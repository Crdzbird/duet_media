@preconcurrency import FlutterMacOS
import AVFoundation
import Foundation

/// A single-camera capture session using `AVCaptureSession`.
///
/// macOS adaptation of the iOS session: the sessionQueue confinement,
/// capture-state lock, per-capture photo delegates, recording pipeline, and
/// in-place camera switching are preserved; the mobile-only device controls
/// (torch, zoom, focus/exposure points), video stabilization, and the
/// iOS-only interruption notifications are removed.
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
    /// `configureCaptureSession` and `switchCamera`).
    private var videoDevice: AVCaptureDevice?

    // Auto-capture. The timer is sessionQueue-confined; the frame-interval
    // fields are advanced per-frame in `captureOutput`, so they live under
    // the capture-state lock (see `frameIntervalCaptureDue`).
    private var autoCaptureTimer: DispatchSourceTimer?
    private var _autoCaptureFrameCounter: Int = 0
    private var _autoCaptureFrameInterval: Int?

    /// Pending switchCamera completion, resolved by the first video frame
    /// delivered AFTER the input swap — resolving at commit time would let
    /// the UI adjust for the new camera while the texture still shows the
    /// old camera's last frame. Armed on sessionQueue, consumed on the video
    /// capture queue — hence the capture-state lock.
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
    // On macOS the analyzer never fires detection events (object detection
    // is unavailable), but the machinery is kept so the session stays
    // structurally identical to the mobile implementations.
    /// Pending auto-stop for the active recording. A single slot is enough
    /// because only one recording runs at a time: it holds either a manual
    /// recording's max-duration stop or a detection recording's sliding
    /// auto-stop. Manual stopRecording cancels whichever is pending.
    private var recordingAutoStopWorkItem: DispatchWorkItem?
    /// Whether the active recording was started by a detection event. Only
    /// such recordings are auto-stopped; manual ones are never touched.
    private var isDetectionTriggeredRecording = false
    /// Hard cap deadline for a detection-started recording. Nil = uncapped.
    private var detectionRecordingCapDeadline: DispatchTime?
    /// Session-level gate for detection auto-photos, accessed only on
    /// sessionQueue.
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
    private var previewIntended = false

    /// Current display rotation in degrees (always 0 on macOS), pushed by
    /// the plugin once at startup and read at recording and stream start
    /// from the camera/session queues — hence the lock, mirroring iOS.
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
        height: Int
    ) {
        self.cameraId = cameraId
        self.cameraTexture = cameraTexture
        self.textureId = textureId
        self.textureRegistry = textureRegistry
        self.flutterApi = flutterApi
        self.targetWidth = width
        self.targetHeight = height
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
                self.sendStateChanged("previewing")
            }
        }
    }

    func startRecording(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?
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
                audioEnabled: audioEnabled
            )
        }
    }

    /// Must run on `sessionQueue`.
    private func startRecordingOnSessionQueue(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?
    ) {
        guard !isRecording else { return }

        let dir = outputDirectory ?? NSTemporaryDirectory()
        let fileName = "duet_\(sanitizedCameraFileTag())_\(Int(Date().timeIntervalSince1970 * 1000)).mp4"
        let fileURL = URL(fileURLWithPath: dir).appendingPathComponent(fileName)

        let writer = MediaFileWriter()
        do {
            // Upright rotation computed at recording start — always 0 on
            // macOS (upright sensors, non-rotating displays); the call keeps
            // the structure of the mobile implementations.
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
                    audioEnabled: audioEnabled, timelapseSpeed: nil
                )
            )
            mediaWriter = writer
            isRecording = true
            sendStateChanged("recording")
            // Manual max-duration auto-stop. The stop goes through the
            // normal stopRecording path so videoFileReady fires.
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
    /// auto-stop so the isRecording guard cannot race them.
    private func stopRecordingOnSessionQueue() {
        guard isRecording else { return }
        isRecording = false
        // The recording is ending (manually or via the auto-stop itself), so
        // any pending auto-stop no longer applies.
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
            // Strict lookup: switching demands an exact device id (from
            // queryDeviceCapabilities); no default-device fallback here.
            guard let newDevice = Self.deviceByUniqueID(cameraId),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice)
            else {
                completion(.failure(PigeonError(
                    code: "CAMERA_NOT_FOUND",
                    message: "Camera device not found for id: \(cameraId)",
                    details: nil)))
                return
            }

            // Camera-specific consumers stop: analysis results are stamped
            // with the old camera id and streamed frames are tagged with it.
            // (Both already run on sessionQueue here.)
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
            // mirroring for the (rare) front-positioned device.
            if let connection = self.videoDataOutput.connection(with: .video) {
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = newDevice.position == .front
                }
            }
            self.captureSession.commitConfiguration()

            if self.captureSession.isRunning {
                // Resolve only once the new camera's frames flow (first
                // captureOutput after the swap) so callers never react to a
                // stale old-camera frame.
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
            cameraId: sanitizedCameraFileTag(),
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
        // Honor the camera target: when this session's camera is not
        // selected, analysis stays off. Manual frame streaming is independent
        // of the analyzer and keeps working either way.
        guard analysisTargets(lensDirection, camera: config.camera ?? .back) else {
            return
        }
        // Fresh analysis, fresh photo cadence gate.
        lastAutoPhotoNs = 0
        // Captured by the analyzer's event closure so the action set and
        // stream parameters live exactly as long as the analysis they belong
        // to. On macOS the analyzer never fires the event (no object
        // detection), but the wiring stays identical to iOS.
        let actions = config.actions
        let stream = config.stream
        let analyzer = FrameAnalyzer(
            flutterApi: flutterApi,
            lensDirection: lensDirection,
            cameraId: cameraId
        ) { [weak self] in
            guard let self = self, let actions = actions else { return }
            self.handleDetectionEvent(actions: actions, stream: stream)
        }
        // Surface analyzer load-time errors (on macOS: any configured model
        // path, since TFLite is not linked) to Dart as capture error events.
        // Wired before configure() so the load attempt inside it is already
        // covered.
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

    /// Must run on `sessionQueue`. Stops frame analysis; any
    /// detection-started recording is stopped through the normal
    /// stopRecording path so videoFileReady still fires. A manually-started
    /// recording is left running.
    private func stopFrameAnalysisOnSessionQueue() {
        frameAnalyzer?.stop()
        frameAnalyzer = nil
        finishDetectionRecordingOnSessionQueue()
    }

    func startStreaming(config: ApiStreamConfig) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            // Honor the manual camera target: a single session owns exactly
            // one camera, so a mismatching target (`.both` always matches)
            // cannot be served — report it instead of silently streaming the
            // wrong camera. Checked on sessionQueue because the lens is
            // derived from the sessionQueue-confined videoDevice.
            guard self.analysisTargets(
                self.lensDirection, camera: config.camera ?? .back
            ) else {
                self.sendError(
                    message: "Requested stream camera is not the active camera "
                        + "(\(self.cameraId)) of this single-camera session",
                    code: "stream_camera_unavailable",
                    cameraId: self.cameraId
                )
                return
            }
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

    // MARK: - Camera Controls (unsupported on macOS)

    // macOS `AVCaptureDevice` has no torch, no zoom factor, and no
    // focus/exposure points of interest. The methods keep the full
    // completion contract of the protocol — resolved on sessionQueue like
    // every other control — but always fail with the documented codes.

    func setTorch(
        enabled: Bool, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(.failure(torchUnavailableError()))
        }
    }

    func setZoom(
        zoom: Double, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(.failure(controlUnsupportedError("Zoom")))
        }
    }

    func setFocusPoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(.failure(controlUnsupportedError("Focus point")))
        }
    }

    func setExposurePoint(
        x: Double?, y: Double?, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(.failure(controlUnsupportedError("Exposure point")))
        }
    }

    // MARK: - Session Notifications

    /// Registers for runtime-error notifications on this session instance.
    /// Removed in `releaseSession`. The iOS interruption notifications do
    /// not exist on macOS. Handler work hops to `sessionQueue`; only
    /// Notification parsing happens on the posting thread.
    private func registerSessionObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionRuntimeError(_:)),
            name: .AVCaptureSessionRuntimeError,
            object: captureSession
        )
    }

    @objc private func sessionRuntimeError(_ notification: Notification) {
        let error = notification.userInfo?[AVCaptureSessionErrorKey] as? NSError
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.sendError(
                message: "Camera runtime error: "
                    + (error?.localizedDescription ?? "unknown"),
                code: "camera_runtime_error",
                cameraId: self.cameraId
            )
            // Best-effort recovery: when the preview is supposed to be
            // running and the session survived, restart capture (macOS has
            // no mediaServicesWereReset distinction to key off).
            if self.previewIntended, !self.captureSession.isRunning {
                self.captureSession.startRunning()
                if self.captureSession.isRunning {
                    self.sendStateChanged("previewing")
                }
            }
        }
    }

    // MARK: - Detection Actions

    /// Executes every enabled detection action. Called from the analyzer's
    /// debounced event callback; recording state mutation hops to the
    /// session queue. Dead in practice on macOS (the analyzer never fires
    /// without object detection) but kept for structural parity.
    private func handleDetectionEvent(
        actions: ApiDetectionActionConfig, stream: ApiStreamConfig?
    ) {
        if actions.takePhoto == true {
            // An explicit photoIntervalMs adds a minimum-interval gate on the
            // session queue; without it every debounced event captures.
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
    /// a `photoCaptured` event reaches Dart.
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
    private func handleDetectionTriggeredRecordingOnSessionQueue(
        outputDirectory: String?,
        durationMs: Int64?,
        maxDurationMs: Int64?,
        videoBitrate: Int64?
    ) {
        if !isRecording {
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
    /// and reschedules it at min(now + [afterMs], hard cap).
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
    /// firing at [deadline].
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

    /// Detection-triggered streaming. State mutation hops to the session
    /// queue.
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
        // Send the upright rotation Dart should apply to each frame — always
        // 0 on macOS (upright sensors, non-rotating displays).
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

    private func sendError(message: String, code: String? = nil, cameraId: String? = nil) {
        let event = ApiCaptureEvent(
            type: "error",
            cameraId: cameraId,
            message: message,
            code: code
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
        // (a crash, not a throw) — fall back rather than crash inside
        // configuration.
        let preset = sessionPresetForResolution()
        if captureSession.canSetSessionPreset(preset) {
            captureSession.sessionPreset = preset
        } else if captureSession.canSetSessionPreset(.high) {
            captureSession.sessionPreset = .high
        }

        // Video input. The initial id may be a generic default from the Dart
        // layer ("back_camera"), so resolution falls back to the system
        // default camera; the session then adopts the device's real uniqueID
        // so switchCamera comparisons and event stamps are exact.
        guard let videoDevice = Self.resolveInitialDevice(for: cameraId),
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
        self.cameraId = videoDevice.uniqueID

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
                // Mirror front-positioned streams so recordings/streams match
                // what users expect from a selfie preview. Desktop cameras
                // rarely report .front, so this is usually a no-op.
                // (No video stabilization on macOS.)
                if videoDevice.position == .front, connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = true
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
    }

    /// Lens of this session's camera, derived from the device's reported
    /// position. Desktop cameras (built-in FaceTime and USB webcams) rarely
    /// report front/back, so `.external` is the common value. Must run on
    /// `sessionQueue` (reads `videoDevice`).
    private var lensDirection: ApiLensDirection {
        switch videoDevice?.position {
        case .front: return .front
        case .back: return .back
        default: return .external
        }
    }

    /// Whether the configured detection target [camera] selects [lens]. On
    /// macOS an `.external` lens (the common case — desktop cameras rarely
    /// report front/back) matches every target: the session owns the only
    /// active camera, so front/back targeting is meaningless for it.
    private func analysisTargets(
        _ lens: ApiLensDirection, camera: ApiDetectionCamera
    ) -> Bool {
        if lens == .external { return true }
        switch camera {
        case .both: return true
        case .front: return lens == .front
        case .back: return lens == .back
        }
    }

    /// Strict device lookup by AVFoundation uniqueID (the ids that
    /// `queryDeviceCapabilities` reports on macOS).
    private static func deviceByUniqueID(_ id: String) -> AVCaptureDevice? {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: DeviceCapabilityInspector.discoveryDeviceTypes,
            mediaType: .video,
            position: .unspecified
        )
        return discoverySession.devices.first { $0.uniqueID == id }
    }

    /// Resolves the initial capture device: an exact uniqueID match first,
    /// then the system default video device (covers the generic
    /// "back_camera"/"front_camera" ids the Dart layer uses when the caller
    /// does not pick a specific camera).
    private static func resolveInitialDevice(for id: String) -> AVCaptureDevice? {
        if let device = deviceByUniqueID(id) {
            return device
        }
        return AVCaptureDevice.default(for: .video)
    }

    /// File-name tag derived from the camera id: AVFoundation uniqueIDs can
    /// contain characters that are hostile in file names (":" etc.), so only
    /// alphanumerics survive (capped for sanity).
    private func sanitizedCameraFileTag() -> String {
        let cleaned = cameraId.filter { $0.isLetter || $0.isNumber }
        let tag = String(cleaned.prefix(16))
        return tag.isEmpty ? "camera" : tag
    }

    private func sessionPresetForResolution() -> AVCaptureSession.Preset {
        // No 4K session preset exists on macOS: uhd2160 requests fall back
        // to 1080p (the `.high` fallback in configureCaptureSession covers
        // hardware that cannot even do that).
        if targetHeight >= 1080 {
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
                // it from its capture queue too); a per-frame main-queue hop
                // would allocate a block per frame and compete with UI work.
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

                // Frame analysis (runs on the analyzer's own queue)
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
