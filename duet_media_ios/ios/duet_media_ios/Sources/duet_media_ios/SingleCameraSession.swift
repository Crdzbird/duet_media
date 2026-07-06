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
    private let cameraId: String

    private var mediaWriter: MediaFileWriter?
    private var isRecording = false

    /// The capture device backing this session, resolved during
    /// configuration. Confined to `sessionQueue` (set in
    /// `configureCaptureSession`, read by the camera controls).
    private var videoDevice: AVCaptureDevice?

    /// Last torch state explicitly set via `setTorch`, confined to
    /// `sessionQueue`. AVCaptureDevice turns the torch off whenever the
    /// session stops or the active format changes, so it is re-applied after
    /// every restart this session controls (preview start, interruption
    /// recovery, media-services reset).
    private var storedTorchEnabled: Bool?

    // Auto-capture
    private var autoCaptureTimer: DispatchSourceTimer?
    private var autoCaptureFrameCounter: Int = 0
    private var autoCaptureFrameInterval: Int?

    // Photo capture completion storage
    private var photoCaptureCompletion: ((Result<String, Error>) -> Void)?
    /// Directory the next captured photo is written to. Nil uses the platform
    /// temp dir. Set per trigger (manual, timer, detection) before capture.
    private var photoCaptureDirectory: String?

    // Frame analysis
    private var frameAnalyzer: FrameAnalyzer?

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

    // Frame streaming (manual or detection-triggered)
    private var frameStreamer: FrameStreamer?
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
                self.reapplyStoredTorchOnSessionQueue()
                self.sendStateChanged("previewing")
            }
        }
    }

    func startRecording(
        outputDirectory: String?, videoBitrate: Int64?, maxDurationMs: Int64?,
        audioEnabled: Bool?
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
                includeAudio: audioEnabled ?? true
            )
            mediaWriter = writer
            isRecording = true
            sendStateChanged("recording")
            // Manual max-duration auto-stop. It shares the single work-item
            // slot with the detection auto-stop — safe because only one
            // recording (manual or detection) runs at a time. The stop goes
            // through the normal stopRecording path so videoFileReady fires.
            if let maxMs = maxDurationMs {
                sessionQueue.async { [weak self] in
                    self?.scheduleRecordingAutoStopOnSessionQueue(
                        at: .now() + .milliseconds(Int(maxMs))
                    )
                }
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
        guard isRecording else { return }
        mediaWriter?.pause()
        sendStateChanged("paused")
    }

    func resumeRecording() {
        guard isRecording else { return }
        mediaWriter?.resume()
        sendStateChanged("recording")
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        // The recording is ending (manually or via the detection auto-stop
        // itself), so any pending auto-stop no longer applies.
        sessionQueue.async { [weak self] in
            self?.cancelRecordingAutoStopOnSessionQueue()
        }
        let camId = cameraId
        let api = flutterApi
        mediaWriter?.finishWriting { url, error in
            Self.sendStateChangedViaApi(api, state: "previewing")
            if let url = url {
                Self.sendCaptureEventViaApi(api, event: ApiCaptureEvent(
                    type: "videoFileReady",
                    filePath: url.path,
                    cameraId: camId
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

    func takePicture(
        cameraId: String?,
        jpegQuality: Int64?,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        // Same settings helper as detection photos: an explicit quality
        // requests JPEG at quality/100; nil keeps the platform defaults.
        let settings = detectionPhotoSettings(
            for: photoOutput, jpegQuality: jpegQuality
        )
        photoCaptureDirectory = nil
        photoCaptureCompletion = completion
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    func startAutoCapture(config: ApiAutoCaptureConfig) {
        stopAutoCapture()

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
            autoCaptureFrameInterval = config.frameCount.map { Int($0) } ?? 30
            autoCaptureFrameCounter = 0
        }
    }

    func stopAutoCapture() {
        autoCaptureTimer?.cancel()
        autoCaptureTimer = nil
        autoCaptureFrameInterval = nil
        autoCaptureFrameCounter = 0
    }

    func startFrameAnalysis(config: ApiFrameAnalysisConfig, flutterApi: DuetMediaFlutterApi) {
        stopFrameAnalysis()
        // Honor the camera target: when this session's lens is not selected,
        // analysis stays off. Manual frame streaming is independent of the
        // analyzer and keeps working either way.
        guard analysisTargets(lensDirection, camera: config.camera ?? .back) else {
            return
        }
        // Fresh analysis, fresh photo cadence gate.
        sessionQueue.async { [weak self] in self?.lastAutoPhotoNs = 0 }
        // Captured by the analyzer's event closure so the action set and
        // stream parameters live exactly as long as the analysis they belong
        // to. The analyzer only fires when at least one action is enabled.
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

    /// Stops frame analysis. A detection-started recording loses its
    /// extension source (and its auto-stop scheduler) when the analyzer goes
    /// away, so the pending auto-stop is cancelled and the recording is
    /// stopped through the normal stopRecording path — videoFileReady events
    /// still fire. A manually-started recording is left running.
    func stopFrameAnalysis() {
        frameAnalyzer?.stop()
        frameAnalyzer = nil
        sessionQueue.async { [weak self] in
            self?.finishDetectionRecordingOnSessionQueue()
        }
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
        stopAutoCapture()
        stopFrameAnalysis()
        if isRecording {
            mediaWriter?.cancelWriting()
            isRecording = false
        }
        NotificationCenter.default.removeObserver(self)
        // Stop synchronously so the session is fully torn down before the
        // coordinator unregisters the texture (no late frames into a dead id).
        sessionQueue.sync {
            previewIntended = false
            cancelRecordingAutoStopOnSessionQueue()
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
        zoom: Double, cameraId: String?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        sessionQueue.async {
            completion(self.controlDeviceOnSessionQueue(cameraId).flatMap { device in
                applyZoom(zoom, to: device)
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
                cameraId: self.cameraId
            )
        }
    }

    @objc private func sessionInterruptionEnded(_ notification: Notification) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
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
                    cameraId: self.cameraId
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
                captureDetectionPhoto(
                    directory: actions.photoOutputDirectory,
                    jpegQuality: actions.photoJpegQuality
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
            handleDetectionTriggeredStreaming(stream: stream)
        }
    }

    /// Captures a detection-triggered photo through the auto-capture path so
    /// a `photoCaptured` event reaches Dart. [directory] overrides the
    /// platform temp dir for this capture (created on demand; nil — or a
    /// directory that cannot be created — keeps the default). [jpegQuality]
    /// (1–100) requests an explicit JPEG quality; nil — or an output without
    /// JPEG support — keeps the platform-default settings.
    private func captureDetectionPhoto(directory: String?, jpegQuality: Int64?) {
        photoCaptureDirectory = ensureOutputDirectory(directory)
        let settings = detectionPhotoSettings(
            for: photoOutput, jpegQuality: jpegQuality
        )
        photoOutput.capturePhoto(with: settings, delegate: self)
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
            startRecording(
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
            self.stopRecording()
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
        stopRecording()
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
                    connection.preferredVideoStabilizationMode = .auto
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

    private func captureAutoPhoto() {
        let settings = AVCapturePhotoSettings()
        photoCaptureDirectory = nil
        photoOutput.capturePhoto(with: settings, delegate: self)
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
            // Update Flutter texture
            if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                cameraTexture.updatePixelBuffer(pixelBuffer)
                // Thread-safe by contract (the official camera plugin calls
                // it from its capture queue too); the old per-frame
                // main-queue hop allocated a block per frame and competed
                // with UI work at up to 60 Hz.
                textureRegistry.textureFrameAvailable(textureId)

                // Frame analysis (runs on the video queue)
                frameAnalyzer?.analyzeBGRAPixelBuffer(pixelBuffer)

                // Frame streaming (pass-through: works without analysis)
                frameStreamer?.processBGRAPixelBuffer(pixelBuffer)
            }

            // Write to file if recording
            if isRecording {
                mediaWriter?.appendVideoBuffer(sampleBuffer)
            }

            // Frame-interval auto-capture
            if let interval = autoCaptureFrameInterval {
                autoCaptureFrameCounter += 1
                if autoCaptureFrameCounter >= interval {
                    autoCaptureFrameCounter = 0
                    captureAutoPhoto()
                }
            }
        } else if output == audioDataOutput {
            if isRecording {
                mediaWriter?.appendAudioBuffer(sampleBuffer)
            }
        }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension SingleCameraSession: AVCapturePhotoCaptureDelegate {

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error = error {
            if let completion = photoCaptureCompletion {
                photoCaptureCompletion = nil
                completion(.failure(error))
            } else {
                sendError(
                    message: error.localizedDescription,
                    code: "PHOTO_CAPTURE_FAILED",
                    cameraId: cameraId
                )
            }
            return
        }

        guard let data = photo.fileDataRepresentation() else {
            let err = NSError(domain: "DuetMedia", code: -1,
                              userInfo: [NSLocalizedDescriptionKey: "No photo data"])
            if let completion = photoCaptureCompletion {
                photoCaptureCompletion = nil
                completion(.failure(err))
            }
            return
        }

        let dir = photoCaptureDirectory ?? NSTemporaryDirectory()
        photoCaptureDirectory = nil
        let fileName = "duet_photo_\(cameraId)_\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
        let filePath = (dir as NSString).appendingPathComponent(fileName)

        do {
            try data.write(to: URL(fileURLWithPath: filePath))
            if let completion = photoCaptureCompletion {
                photoCaptureCompletion = nil
                completion(.success(filePath))
            } else {
                // Auto-capture event
                let event = ApiCaptureEvent(
                    type: "photoCaptured",
                    filePath: filePath,
                    cameraId: cameraId
                )
                DispatchQueue.main.async { [weak self] in
                    self?.flutterApi.onCaptureEvent(event: event) { _ in }
                }
            }
        } catch {
            if let completion = photoCaptureCompletion {
                photoCaptureCompletion = nil
                completion(.failure(error))
            }
        }
    }
}
