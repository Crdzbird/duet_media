package ni.devotion.duet_media

import android.content.Context
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.TotalCaptureResult
import android.os.SystemClock
import java.io.File

/**
 * One camera with a preview, and everything the app can do with it.
 *
 * All state belongs to the thread of the session, so nothing here needs a lock.
 *
 * @param setupFor describes the camera with the given id. It is asked again
 *   when the camera is switched.
 */
internal class SingleCameraSession(
    private val context: Context,
    private val manager: CameraSessionManager,
    initialCameraId: String,
    private val setupFor: (String) -> CameraSetup,
) : CameraSession {

    private val thread: SessionThread = SessionThread("DuetMedia-Camera") {
        manager.sendError("operation_error", it, camera.cameraId)
    }
    private val handler = thread.handler
    private val thermal = ThermalState()
    private val switch = CameraSwitch(handler)
    private val still = StillCapture(
        handler = handler,
        defaultFolder = File(context.cacheDir, "photos"),
        displayRotation = { manager.displayRotationDegrees },
        store = manager::storePhoto,
    )
    private val autoCapture: AutoCapture = AutoCapture(
        handler = handler,
        canTake = { !still.isBusy },
        take = ::takeAutomaticPhoto,
    )
    private val limitReached = Runnable { endRecording() }
    private val recorder: SessionRecorder = SessionRecorder(
        events = manager,
        autoStop = RecordingAutoStop(
            now = SystemClock::elapsedRealtime,
            arm = { handler.postDelayed(limitReached, it) },
            disarm = { handler.removeCallbacks(limitReached) },
        ),
    )
    private val detections: DetectionResponder = DetectionResponder(
        autoStop = recorder.autoStop,
        now = SystemClock::elapsedRealtime,
        canRecord = { !recorder.isBusy },
        record = { beginRecording(detectionRecording(context, it, manager.hasSound)) },
    )

    private val opener = CameraOpener(context, handler) { quitWhenSettled() }

    /** Identifies the open the session waits for; any other is closed. */
    private var opening: Any? = null
    private var released = false

    /** The recording whose last frames are on the way. */
    private var ending: ActiveRecording? = null
    private val isEnding get() = ending != null && ending === recorder.current

    private val owner = object : CameraUnit.Owner {
        override val isDual = false
        override val keepsReader get() = recorder.isBusy
        override fun rebuild(unit: CameraUnit) = rebuildSession()
    }

    private val frames = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(
            session: CameraCaptureSession,
            request: CaptureRequest,
            result: TotalCaptureResult,
        ) {
            val isCurrent = session === camera.session
            if (switch.isPending && isCurrent) switch.complete(camera.cameraId)
            autoCapture.onFrame()
        }
    }

    /** Read from other threads for [perfStats]. */
    @Volatile
    private var camera: CameraUnit = unitFor(initialCameraId)

    private fun unitFor(cameraId: String) = CameraUnit(
        setup = setupFor(cameraId),
        handler = handler,
        frameHandler = handler,
        still = still,
        thermal = thermal,
        manager = manager,
        frameCallback = frames,
        owner = owner,
    )

    override fun startPreview() {
        thread.run { open() }
    }

    /** Opening twice would make the two opens push each other out. */
    private fun open() {
        if (released || opening != null) return
        val unit = camera
        if (unit.device != null) {
            if (unit.session == null) showPreview()
            return
        }
        val token = Any()
        opening = token
        unit.commands.opening()
        try {
            opener.open(unit.cameraId, OpenResult(unit, token))
        } catch (e: Exception) {
            val reason = CameraLossReason.fromOpenFailure(e)
            if (reason == null) {
                opening = null
                unit.commands.settled()
                throw e
            }
            lose(reason, "Camera open refused: ${CameraLossReason.describe(reason)}")
        }
    }

    private inner class OpenResult(
        private val unit: CameraUnit,
        private val token: Any,
    ) : CameraOpener.Result {
        override fun onOpened(device: CameraDevice) {
            if (opening !== token) {
                device.close()
                return
            }
            opening = null
            unit.device = device
            try {
                unit.openPhotoReader(photoSizeFor(unit.profile, unit.resolution))
                showPreview()
            } catch (e: Exception) {
                onPreviewFailed("Failed to start the preview: ${e.message}")
            }
        }

        override fun onLost(device: CameraDevice, reason: String, detail: String) {
            val isOurs = opening === token || device === unit.device
            device.close()
            if (isOurs) lose(reason, "Camera $detail")
        }
    }

    /**
     * The camera is gone. The session goes back to how it was before
     * [startPreview]: what was recorded is announced first, then the reason,
     * and the new state last, so the app sees why before it starts again.
     */
    private fun lose(reason: String, message: String) {
        val code = CameraLossReason.errorCode(reason)
        opening = null
        camera.device = null
        switch.fail(code, message)
        finishRecording()
        recorder.abandonStart()
        camera.close()
        autoCapture.stop()
        detections.clear()
        still.fail("Camera lost: $message")
        manager.sendError(code, message, camera.cameraId, reason)
        manager.sendStateChanged("initialized")
    }

    private fun showPreview() = camera.startSession(
        recorder = null,
        events = object : CameraUnit.Events {
            override fun onRunning() = manager.sendStateChanged("previewing")
            override fun onFailed(message: String) = onPreviewFailed(message)
        },
    )

    private fun onPreviewFailed(message: String) {
        switch.fail("session_error", message)
        manager.sendError("session_error", message, camera.cameraId)
        if (camera.session == null) camera.commands.settled()
    }

    private fun restorePreview() {
        if (camera.device == null) return
        try {
            camera.feed.shrinkReader()
            showPreview()
        } catch (e: Exception) {
            onPreviewFailed("Failed to restore the preview: ${e.message}")
        }
    }

    private fun rebuildSession() {
        if (isEnding) return
        val recording = recorder.current
        if (recording == null) {
            showPreview()
            return
        }
        showRecording(recording)
    }

    override fun stopPreview() {
        thread.run {
            afterRecording {
                opening = null
                switch.fail("session_error", "Preview stopped during camera switch")
                still.fail("Preview stopped during the capture")
                camera.closeSession(dropPending = !recorder.isBusy)
                manager.sendStateChanged("initialized")
            }
        }
    }

    /** Runs [command] now, or when a recording that ends has ended. */
    private fun afterRecording(command: () -> Unit) {
        if (isEnding) camera.commands.whenOpen(command) else command()
    }

    override fun startRecording(request: RecordingRequest) {
        thread.run {
            if (request.composite == null) {
                camera.commands.whenOpen { beginRecording(request) }
                return@run
            }
            val message = "Composite recording requires a dual-camera session"
            manager.sendError("unsupported", message, camera.cameraId)
            recorder.refused()
        }
    }

    private fun beginRecording(request: RecordingRequest) {
        if (released) return
        if (camera.device == null) {
            manager.sendError("no_camera", "Camera not opened", camera.cameraId)
            recorder.refused()
            return
        }
        if (!recorder.reserve()) {
            manager.sendError("recording_error", "Recording already in progress", camera.cameraId)
            return
        }
        try {
            val recording = prepareRecording(request)
            recorder.prepared(recording)
            showRecording(recording)
            request.maxDurationMs?.let(recorder.autoStop::schedule)
        } catch (e: Exception) {
            val message = "Failed to start recording: ${e.message}"
            recorder.fail("recording_error", message, camera.cameraId)
            if (camera.session == null) restorePreview()
        }
    }

    private fun prepareRecording(request: RecordingRequest): ActiveRecording {
        val unit = camera
        val spec = videoSpec(
            unit = unit,
            request = request,
            file = VideoFiles(context, request.folder).named(unit.cameraId),
            defaultBitrate = DEFAULT_BITRATE,
            displayRotation = manager.displayRotationDegrees,
        )
        val engine = when (request.engine) {
            "mediaCodec" -> codecRecorder(spec)
            else -> mediaRecorder(spec)
        }
        return ActiveRecording(
            takes = listOf(ActiveRecording.Take(engine, spec.file, unit.cameraId)),
            surfaces = mapOf(unit.cameraId to engine.surface),
        )
    }

    private fun mediaRecorder(spec: VideoSpec): RecordingEngine = MediaRecorderEngine(
        preparedMediaRecorder(
            context, spec,
            onEvent = { code, message -> manager.sendError(code, message, camera.cameraId) },
            onLimit = { endRecording() },
        ),
    )

    private fun showRecording(recording: ActiveRecording) = camera.startSession(
        recorder = recording.surfaceOf(camera.cameraId),
        events = object : CameraUnit.Events {
            override fun accepts(): Boolean {
                if (!recorder.isCancelled) return true
                recorder.abandonStart()
                restorePreview()
                return false
            }

            override fun onRunning() = recorder.start()

            override fun onFailed(message: String) {
                recorder.fail("session_error", message, camera.cameraId)
                restorePreview()
            }

            override fun onStale(cameraGone: Boolean) {
                if (cameraGone) recorder.abandonStart()
            }
        },
    )

    override fun pauseRecording() {
        thread.run { camera.commands.whenOpen(recorder::pause) }
    }

    override fun resumeRecording() {
        thread.run { camera.commands.whenOpen(recorder::resume) }
    }

    override fun stopRecording() {
        thread.run { camera.commands.whenOpen { endRecording(forApp = true) } }
    }

    private fun endRecording(forApp: Boolean = false) {
        if (isEnding) return
        if (!recorder.isRunning) {
            recorder.stop(forApp)
            return
        }
        val recording = recorder.current ?: return
        ending = recording
        camera.stopFrames(recording) {
            if (isEnding) finishRecording()
            camera.commands.opened()
        }
    }

    private fun finishRecording() {
        if (!recorder.stop()) return
        ending = null
        manager.sendStateChanged("previewing")
        restorePreview()
    }

    override fun takePicture(
        cameraId: String?,
        options: StillCapture.Options,
        onResult: (Result<String>) -> Unit,
    ) = thread.runFor(onResult) {
        camera.commands.whenSettled {
            thread.runFor(onResult) { takePhoto(options, onResult) }
        }
    }

    private fun takePhoto(options: StillCapture.Options, onResult: (Result<String>) -> Unit) {
        val source = camera.photoSource()
        if (source == null) {
            onResult(Result.failure(FlutterError("no_camera", "Camera not ready")))
            return
        }
        still.take(source, options, onResult)
    }

    private fun takeAutomaticPhoto() = takePhoto(StillCapture.Options()) { result ->
        result.onFailure {
            manager.sendError("auto_capture_error", it.message ?: "Unknown error", camera.cameraId)
        }
    }

    override fun startAutoCapture(config: ApiAutoCaptureConfig) {
        thread.run {
            autoCapture.start(config)
            manager.sendStateChanged("autoCapturing")
        }
    }

    override fun stopAutoCapture() {
        thread.run { autoCapture.stop() }
    }

    override fun startFrameAnalysis(
        config: ApiFrameAnalysisConfig,
        flutterApi: DuetMediaFlutterApi,
        onReady: (Result<Unit>) -> Unit,
    ) = thread.runFor(onReady) {
        startAnalysis(config, flutterApi)
        onReady(Result.success(Unit))
    }

    private fun startAnalysis(config: ApiFrameAnalysisConfig, flutterApi: DuetMediaFlutterApi) {
        val unit = camera
        thermal.eco = config.powerProfile == "eco"
        unit.feed.stopAnalyzer()
        if (!unit.matches(config.camera)) {
            unit.feed.releaseReader()
            val message = "Analysis of the ${config.camera?.name?.lowercase()} camera was " +
                "requested, but the session runs the other one"
            manager.sendError("analysis_camera_unavailable", message, unit.cameraId)
            return
        }
        detections.configure(config, photoIntervalMs = 0)
        val analyzer = FrameAnalyzer(
            flutterApi, unit.cameraId, unit.profile.lensDirection,
            onDetectionEvent = { classId ->
                thread.run {
                    detections.onDetection(classId, unit.feed) { options -> takePhoto(options) {} }
                }
            },
            onModelLoadError = { manager.sendError("model_load_failed", it, unit.cameraId) },
            uprightRotation = { unit.profile.captureOrientation(manager.displayRotationDegrees) },
        )
        analyzer.configure(config)
        unit.feed.startAnalysis(analyzer)
    }

    override fun stopFrameAnalysis() {
        thread.run {
            camera.feed.stopAnalyzer()
            if (detections.ownsRecording) endRecording()
            detections.clear()
            camera.feed.releaseReader()
        }
    }

    override fun setAnalysisSuspended(suspended: Boolean) {
        thread.run { camera.feed.suspendAnalysis(suspended) }
    }

    override fun setDetectionModel(modelPath: String, onDone: (Result<Unit>) -> Unit) =
        thread.runFor(onDone) {
            swapModel(listOfNotNull(camera.feed.analyzer), modelPath, onDone)
        }

    override fun startStreaming(config: ApiStreamConfig) {
        thread.run {
            if (camera.matches(config.camera)) {
                camera.feed.startStream(config, defaultDurationMs = null)
                return@run
            }
            val message =
                "Requested stream camera ${config.camera} does not match the active camera"
            manager.sendError("stream_camera_unavailable", message, camera.cameraId)
        }
    }

    override fun stopStreaming() {
        thread.run { camera.feed.stopStream() }
    }

    override fun perfStats(): Map<String, AnalyzerPerfStats> {
        val unit = camera
        val analyzer = unit.feed.analyzer ?: return emptyMap()
        return mapOf(unit.cameraId to analyzer.perfStats())
    }

    override fun control(
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
        change: (CameraControls) -> Result<Unit>,
    ) = thread.runFor(onResult) {
        val active = camera.cameraId
        if (cameraId != null && cameraId != active) {
            val message = "Camera $cameraId is not part of this session (active: $active)"
            onResult(Result.failure(FlutterError("invalid_camera_id", message)))
            return@runFor
        }
        onResult(change(camera.controls))
    }

    override fun switchCamera(cameraId: String, onResult: (Result<Unit>) -> Unit) =
        thread.runFor(onResult) { afterRecording { switchNow(cameraId, onResult) } }

    private fun switchNow(cameraId: String, onResult: (Result<Unit>) -> Unit) {
        val refusal = refusalToSwitch(cameraId)
        if (refusal != null || cameraId == camera.cameraId) {
            onResult(refusal?.let { Result.failure(it) } ?: Result.success(Unit))
            return
        }
        replaceCamera(cameraId, onResult)
    }

    private fun refusalToSwitch(cameraId: String): FlutterError? {
        val cameras = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        return when {
            released -> FlutterError("session_error", "Camera session released")
            recorder.isBusy -> FlutterError("unsupported", "Cannot switch cameras while recording")
            cameraId !in cameras.cameraIdList ->
                FlutterError("no_camera", "Unknown cameraId: $cameraId")
            else -> null
        }
    }

    /**
     * Closes the old camera before the new one opens. Opening the new one first
     * was tried on a Pixel 7 Pro and is not faster, see
     * `baselines/pixel-7-pro.md`.
     */
    private fun replaceCamera(cameraId: String, onResult: (Result<Unit>) -> Unit) {
        val wasPreviewing = camera.device != null || opening != null
        switch.fail("session_error", "Camera switch superseded by a newer switch")
        opening = null
        still.fail("Camera switched during the capture")
        detections.clear()
        val oldSize = camera.resolution
        val next = unitFor(cameraId)
        next.hasPreviewSurface = camera.hasPreviewSurface
        camera.close()
        next.resize(next.resolution)
        camera = next
        val answer = { result: Result<Unit> ->
            if (next.resolution != oldSize) manager.sendPreviewSize(next.resolution, cameraId)
            onResult(result)
        }
        if (!wasPreviewing) {
            answer(Result.success(Unit))
            return
        }
        switch.begin(answer)
        open()
    }

    override fun onPreviewSurfaceAvailable(isPrimary: Boolean) = setPreviewSurface(true)

    override fun onPreviewSurfaceCleanup(isPrimary: Boolean) = setPreviewSurface(false)

    private fun setPreviewSurface(available: Boolean) {
        thread.run {
            camera.hasPreviewSurface = available
            rebuildSession()
        }
    }

    override fun onThermalStatusChanged(status: Int) {
        thread.run {
            if (status == thermal.status) return@run
            thermal.status = status
            camera.feed.refreshThermal()
            if (!ThermalLadder.isEmergency(status)) return@run
            endRecording()
            stopFrameAnalysis()
            stopStreaming()
        }
    }

    override fun release(onReleased: () -> Unit) {
        val posted = thread.run {
            try {
                close()
            } finally {
                if (opener.unsettled > 0) thread.quitAfter(OPEN_TIMEOUT_MS)
                quitWhenSettled()
                onReleased()
            }
        }
        if (!posted) onReleased()
    }

    private fun close() {
        released = true
        opening = null
        autoCapture.stop()
        detections.clear()
        still.fail("Camera session released")
        switch.fail("session_error", "Session released")
        camera.close()
        recorder.close()
    }

    private fun quitWhenSettled() {
        if (released && opener.unsettled == 0) thread.quitAfter(CLOSE_CALLBACKS_MS)
    }

    private companion object {
        const val DEFAULT_BITRATE = 10_000_000

        /** How long a released session waits for a camera that still opens. */
        const val OPEN_TIMEOUT_MS = 5_000L

        /** How long the camera service may still call back after a close. */
        const val CLOSE_CALLBACKS_MS = 300L
    }
}
