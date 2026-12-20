package ni.devotion.duet_media

import android.content.Context
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.TotalCaptureResult
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import androidx.annotation.RequiresApi
import java.io.File

/**
 * The back and the front camera at the same time, each with its own preview.
 *
 * Both cameras belong to one thread, the thread of the session. A second thread
 * only reads the analysis frames of the front camera, so the two cameras do not
 * wait for each other.
 *
 * A recording starts when both cameras are ready, and ends for both: a file of
 * only one camera is never left behind by a start that failed.
 */
@RequiresApi(Build.VERSION_CODES.R)
internal class DualCameraSession(
    private val context: Context,
    private val manager: CameraSessionManager,
    backSetup: CameraSetup,
    frontSetup: CameraSetup,
) : CameraSession {

    private val thread: SessionThread = SessionThread("DuetMedia-Dual") {
        manager.sendError("operation_error", it)
    }
    private val handler = thread.handler
    private val frontThread = SessionThread("DuetMedia-Dual-Front") {}
    private val thermal = ThermalState()
    private val budget = DualStreamBudget(manager)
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

    /** The open of both cameras the session waits for. */
    private var opening: Opening? = null
    private var released = false

    /** The recording whose last frames are on the way. */
    private var ending: ActiveRecording? = null
    private val isEnding get() = ending != null && ending === recorder.current

    /** The cameras whose recording session is ready, while one starts. */
    private val readyToRecord = mutableSetOf<CameraUnit>()

    /** Runs the analysis of both cameras, so they share the processor. */
    private var analysisThread: HandlerThread? = null

    private val owner = object : CameraUnit.Owner {
        override val isDual = true
        override val keepsReader get() = recorder.isRunning
        override fun rebuild(unit: CameraUnit) = rebuildSession(unit)
    }

    private val backFrames = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(
            session: CameraCaptureSession,
            request: CaptureRequest,
            result: TotalCaptureResult,
        ) = autoCapture.onFrame()
    }

    private val back = unitFor(backSetup, handler, backFrames)
    private val front = unitFor(frontSetup, frontThread.handler, frameCallback = null)
    private val units = listOf(back, front)

    private fun unitFor(
        setup: CameraSetup,
        frameHandler: Handler,
        frameCallback: CameraCaptureSession.CaptureCallback?,
    ) = CameraUnit(
        setup = setup,
        handler = handler,
        frameHandler = frameHandler,
        still = still,
        thermal = thermal,
        manager = manager,
        frameCallback = frameCallback,
        owner = owner,
    )

    private fun unitOf(cameraId: String?): CameraUnit? =
        if (cameraId == null) back else units.firstOrNull { it.cameraId == cameraId }

    private fun unitsFor(target: ApiDetectionCamera?): List<CameraUnit> = when (target) {
        null, ApiDetectionCamera.BACK -> listOf(back)
        ApiDetectionCamera.FRONT -> listOf(front)
        ApiDetectionCamera.BOTH -> units
    }

    /** One attempt to open both cameras; [waiting] have not answered yet. */
    private class Opening(val waiting: MutableSet<CameraUnit>)

    override fun startPreview() {
        thread.run { open() }
    }

    private fun open() {
        if (released || opening != null) return
        if (units.any { it.device != null }) {
            units.filter { it.session == null }.forEach(::showPreview)
            return
        }
        if (concurrentCameras(context).none { set -> units.all { it.cameraId in set } }) {
            manager.sendError(
                "dual_camera_unsupported",
                "Cameras ${back.cameraId} and ${front.cameraId} cannot run concurrently",
            )
            return
        }
        val attempt = Opening(units.toMutableSet())
        opening = attempt
        units.forEach { it.commands.opening() }
        handler.postDelayed({ if (opening === attempt) failOpen() }, OPEN_TIMEOUT_MS)
        units.forEach { if (opening === attempt) open(it, attempt) }
    }

    private fun open(unit: CameraUnit, attempt: Opening) {
        try {
            opener.open(unit.cameraId, OpenResult(unit, attempt))
        } catch (e: Exception) {
            cancelOpen()
            val reason = CameraLossReason.fromOpenFailure(e) ?: throw e
            val message = "Camera open refused: ${CameraLossReason.describe(reason)}"
            manager.sendCameraLost(reason, message, unit.cameraId)
        }
    }

    private inner class OpenResult(
        private val unit: CameraUnit,
        private val attempt: Opening,
    ) : CameraOpener.Result {
        override fun onOpened(device: CameraDevice) {
            if (opening !== attempt) {
                device.close()
                return
            }
            unit.device = device
            answered()
        }

        override fun onLost(device: CameraDevice, reason: String, detail: String) {
            val isBound = device === unit.device
            device.close()
            val message = "${if (unit === back) "Primary" else "Secondary"} camera $detail"
            if (opening === attempt) {
                unit.device = null
                manager.sendCameraLost(reason, message, unit.cameraId)
                attempt.waiting.remove(unit)
                failOpen()
                return
            }
            if (isBound) lose(unit, reason, message)
        }

        private fun answered() {
            attempt.waiting.remove(unit)
            if (attempt.waiting.isNotEmpty()) return
            opening = null
            try {
                units.forEach { it.openPhotoReader(it.resolution) }
                units.forEach(::showPreview)
            } catch (e: Exception) {
                cancelOpen()
                val message = "Failed to start the preview: ${e.message}"
                manager.sendError("dual_camera_error", message)
            }
        }
    }

    private fun failOpen() {
        cancelOpen()
        manager.sendError("dual_camera_error", "Failed to open both cameras")
    }

    /** One camera alone is no use here, so the other one is closed as well. */
    private fun cancelOpen() {
        opening = null
        units.forEach {
            it.device?.close()
            it.device = null
        }
        units.forEach { it.commands.settled() }
    }

    private fun whenOpen(command: () -> Unit) =
        back.commands.whenOpen { front.commands.whenOpen(command) }

    /**
     * One camera is gone, and the session with it: the other one closes too.
     * What was recorded is announced first, then the reason, and the new state
     * last, so the app sees why before it starts again.
     */
    private fun lose(lost: CameraUnit, reason: String, message: String) {
        lost.device = null
        if (recorder.stop()) manager.sendStateChanged("previewing")
        recorder.abandonStart()
        units.forEach { it.close() }
        stopSharedAnalysis()
        autoCapture.stop()
        detections.clear()
        still.fail("Camera lost: $message")
        manager.sendError(CameraLossReason.errorCode(reason), message, lost.cameraId, reason)
        manager.sendStateChanged("initialized")
    }

    private fun showPreview(unit: CameraUnit) {
        budget.fit(unit, recorder = null)
        unit.startSession(
            recorder = null,
            events = object : CameraUnit.Events {
                override fun onRunning() {
                    if (unit === back) manager.sendStateChanged("previewing")
                }

                override fun onFailed(message: String) =
                    manager.sendError("session_error", message, unit.cameraId)
            },
        )
    }

    /** Shows both previews after a recording; a camera may be gone by then. */
    private fun restorePreviews(stopped: List<CameraUnit> = units) {
        for (unit in stopped) {
            if (unit.device == null) continue
            try {
                unit.feed.shrinkReader()
                showPreview(unit)
            } catch (e: Exception) {
                val message = "Failed to restore the preview: ${e.message}"
                manager.sendError("session_error", message, unit.cameraId)
            }
        }
    }

    private fun rebuildSession(unit: CameraUnit) {
        if (isEnding) return
        val recording = recorder.current
        if (recording == null) {
            showPreview(unit)
            return
        }
        showRecording(unit, recording)
    }

    override fun stopPreview() {
        thread.run { if (isEnding) whenOpen(::closeSessions) else closeSessions() }
    }

    private fun closeSessions() {
        if (opening != null) cancelOpen()
        still.fail("Preview stopped during the capture")
        units.forEach { it.closeSession(dropPending = !recorder.isBusy) }
        manager.sendStateChanged("initialized")
    }

    override fun startRecording(request: RecordingRequest) {
        thread.run {
            if (request.engine == "mediaCodec" && request.composite == null) {
                val message = "mediaCodec engine is single-camera-only: " +
                    "dual recording uses MediaRecorder"
                manager.sendCaptureEvent(ApiCaptureEvent(type = "info", message = message))
            }
            whenOpen { beginRecording(request) }
        }
    }

    private fun beginRecording(request: RecordingRequest) {
        if (released) return
        val missing = units.firstOrNull { it.device == null }
        if (missing != null) {
            val name = if (missing === back) "Primary" else "Secondary"
            manager.sendError("no_camera", "$name camera not opened", missing.cameraId)
            recorder.refused()
            return
        }
        if (!recorder.reserve()) {
            manager.sendError("recording_error", "Recording already in progress")
            return
        }
        try {
            val recording = prepareRecording(request)
            recorder.prepared(recording)
            units.forEach { showRecording(it, recording) }
            request.maxDurationMs?.let(recorder.autoStop::schedule)
        } catch (e: Exception) {
            recorder.fail("recording_error", "Failed to start dual recording: ${e.message}")
            restorePreviews(units.filter { it.session == null })
        }
    }

    private fun prepareRecording(request: RecordingRequest): ActiveRecording {
        val files = VideoFiles(context, request.folder)
        val composite = request.composite ?: return separateFiles(request, files)
        val main = if (composite.frontIsMain == true) front else back
        return compositeRecording(
            main = main,
            inset = if (main === back) front else back,
            layout = composite,
            spec = specOf(main, request, files.named("composite")),
            displayRotation = manager.displayRotationDegrees,
            reportAs = back.cameraId,
        )
    }

    private fun specOf(unit: CameraUnit, request: RecordingRequest, file: File) = videoSpec(
        unit = unit,
        request = request,
        file = file,
        defaultBitrate = DEFAULT_BITRATE,
        displayRotation = manager.displayRotationDegrees,
    )

    private fun separateFiles(request: RecordingRequest, files: VideoFiles): ActiveRecording {
        val takes = mutableListOf<ActiveRecording.Take>()
        try {
            units.forEach { unit ->
                val file = files.named(unit.cameraId)
                takes += ActiveRecording.Take(fittingRecorder(unit, request, file), file, unit.cameraId)
            }
        } catch (e: Exception) {
            ActiveRecording(takes, emptyMap()).abandon()
            throw e
        }
        return ActiveRecording(takes, takes.associate { it.cameraId to it.engine.surface })
    }

    /**
     * Prepares the recorder of [unit]. The size of a recorder cannot change, so
     * when the camera has to go smaller to record, it is made again.
     */
    private fun fittingRecorder(
        unit: CameraUnit,
        request: RecordingRequest,
        file: File,
    ): RecordingEngine {
        while (true) {
            val size = unit.resolution
            val engine = MediaRecorderEngine(
                preparedMediaRecorder(
                    context, specOf(unit, request, file),
                    onEvent = { code, text -> manager.sendError(code, text, unit.cameraId) },
                    onLimit = { endRecording() },
                ),
            )
            budget.fit(unit, engine.surface)
            if (unit.resolution == size) return engine
            engine.abandonAndRelease()
        }
    }

    private fun showRecording(unit: CameraUnit, recording: ActiveRecording) {
        readyToRecord -= unit
        unit.startSession(recording.surfaceOf(unit.cameraId), RecordingEvents(unit, recording))
    }

    private inner class RecordingEvents(
        private val unit: CameraUnit,
        private val recording: ActiveRecording,
    ) : CameraUnit.Events {
        override fun accepts(): Boolean {
            if (recorder.isCancelled) {
                recorder.abandonStart()
                restorePreviews()
            }
            return recorder.current === recording
        }

        override fun onRunning() {
            readyToRecord += unit
            if (readyToRecord.containsAll(units)) recorder.start()
        }

        override fun onFailed(message: String) {
            recorder.fail("session_error", message, unit.cameraId)
            restorePreviews()
        }

        override fun onStale(cameraGone: Boolean) {
            if (cameraGone) recorder.abandonStart()
        }
    }

    override fun pauseRecording() {
        thread.run { whenOpen(recorder::pause) }
    }

    override fun resumeRecording() {
        thread.run { whenOpen(recorder::resume) }
    }

    override fun stopRecording() {
        thread.run { whenOpen { endRecording(forApp = true) } }
    }

    private fun endRecording(forApp: Boolean = false) {
        if (isEnding) return
        if (!recorder.isRunning) {
            recorder.stop(forApp)
            return
        }
        val recording = recorder.current ?: return
        ending = recording
        val writing = units.toMutableSet()
        units.forEach { unit ->
            unit.stopFrames(recording) {
                writing -= unit
                if (writing.isEmpty()) finishRecording()
            }
        }
    }

    private fun finishRecording() {
        if (isEnding && recorder.stop()) {
            ending = null
            manager.sendStateChanged("previewing")
            restorePreviews()
        }
        units.forEach { it.commands.opened() }
    }

    override fun takePicture(
        cameraId: String?,
        options: StillCapture.Options,
        onResult: (Result<String>) -> Unit,
    ) = thread.runFor(onResult) {
        val unit = unitOf(cameraId)
        if (unit != null) {
            unit.commands.whenSettled {
                thread.runFor(onResult) { takePhoto(unit, options, onResult) }
            }
            return@runFor
        }
        val message = "Unknown cameraId: $cameraId (session cameras: " +
            "${back.cameraId}, ${front.cameraId})"
        onResult(Result.failure(FlutterError("invalid_camera_id", message)))
    }

    private fun takePhoto(
        unit: CameraUnit,
        options: StillCapture.Options,
        onResult: (Result<String>) -> Unit,
    ) {
        val source = unit.photoSource()
        if (source == null) {
            onResult(Result.failure(FlutterError("no_camera", "Camera not ready: ${unit.cameraId}")))
            return
        }
        still.take(source, options, onResult)
    }

    private fun takeAutomaticPhoto() = takePhoto(back, StillCapture.Options()) { result ->
        result.onFailure {
            manager.sendError("auto_capture_error", it.message ?: "Unknown error", back.cameraId)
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
        stopAnalyzers()
        thermal.eco = config.powerProfile == "eco"
        detections.configure(
            config,
            photoIntervalMs = config.actions?.photoIntervalMs
                ?: config.debounceMs
                ?: DEFAULT_PHOTO_INTERVAL_MS,
        )
        val analyzed = unitsFor(config.camera)
        val worker = if (analyzed.size > 1) startSharedAnalysis() else null
        for (unit in units) {
            if (unit !in analyzed) {
                unit.feed.releaseReader()
                continue
            }
            val analyzer = analyzerFor(unit, flutterApi, worker)
            analyzer.configure(config)
            unit.feed.startAnalysis(analyzer)
        }
    }

    private fun analyzerFor(
        unit: CameraUnit,
        flutterApi: DuetMediaFlutterApi,
        worker: Handler?,
    ) = FrameAnalyzer(
        flutterApi, unit.cameraId,
        if (unit === front) ApiLensDirection.FRONT else ApiLensDirection.BACK,
        onDetectionEvent = { classId ->
            thread.run {
                detections.onDetection(classId, unit.feed) { takePhoto(unit, it) {} }
            }
        },
        onModelLoadError = { manager.sendError("model_load_failed", it, unit.cameraId) },
        uprightRotation = { unit.profile.captureOrientation(manager.displayRotationDegrees) },
        sharedWorker = worker,
    )

    private fun startSharedAnalysis(): Handler {
        val worker = HandlerThread("DuetMedia-Dual-Analysis").apply { start() }
        analysisThread = worker
        return Handler(worker.looper)
    }

    private fun stopAnalyzers() {
        units.forEach { it.feed.stopAnalyzer() }
        stopSharedAnalysis()
    }

    /**
     * Quits the shared analysis thread. Each analyzer closes its detector on
     * it, from the thread of its own camera, so the quit takes the same way
     * and arrives behind both.
     */
    private fun stopSharedAnalysis() {
        val worker = analysisThread ?: return
        analysisThread = null
        handler.post {
            val queued = frontThread.handler.post {
                Handler(worker.looper).post { worker.quitSafely() }
            }
            if (!queued) worker.quitSafely()
        }
    }

    override fun stopFrameAnalysis() {
        thread.run {
            stopAnalyzers()
            if (detections.ownsRecording) endRecording()
            detections.clear()
            units.forEach { it.feed.releaseReader() }
        }
    }

    override fun setAnalysisSuspended(suspended: Boolean) {
        thread.run { units.forEach { it.feed.suspendAnalysis(suspended) } }
    }

    override fun setDetectionModel(modelPath: String, onDone: (Result<Unit>) -> Unit) =
        thread.runFor(onDone) {
            swapModel(units.mapNotNull { it.feed.analyzer }, modelPath, onDone)
        }

    override fun startStreaming(config: ApiStreamConfig) {
        thread.run {
            unitsFor(config.camera).forEach { it.feed.startStream(config, defaultDurationMs = null) }
        }
    }

    override fun stopStreaming() {
        thread.run { units.forEach { it.feed.stopStream() } }
    }

    override fun perfStats(): Map<String, AnalyzerPerfStats> = buildMap {
        units.forEach { unit -> unit.feed.analyzer?.let { put(unit.cameraId, it.perfStats()) } }
    }

    override fun control(
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
        change: (CameraControls) -> Result<Unit>,
    ) = thread.runFor(onResult) {
        val unit = unitOf(cameraId)
        if (unit != null) {
            onResult(change(unit.controls))
            return@runFor
        }
        val message = "Camera $cameraId is not part of this session " +
            "(primary: ${back.cameraId}, secondary: ${front.cameraId})"
        onResult(Result.failure(FlutterError("invalid_camera_id", message)))
    }

    override fun switchCamera(cameraId: String, onResult: (Result<Unit>) -> Unit) {
        val message = "switchCamera is not available in dual mode"
        onResult(Result.failure(FlutterError("unsupported", message)))
    }

    override fun onPreviewSurfaceAvailable(isPrimary: Boolean) =
        setPreviewSurface(if (isPrimary) back else front, true)

    override fun onPreviewSurfaceCleanup(isPrimary: Boolean) =
        setPreviewSurface(if (isPrimary) back else front, false)

    private fun setPreviewSurface(unit: CameraUnit, available: Boolean) {
        thread.run {
            unit.hasPreviewSurface = available
            if (unit.device != null) rebuildSession(unit)
        }
    }

    override fun onThermalStatusChanged(status: Int) {
        thread.run {
            if (status == thermal.status) return@run
            thermal.status = status
            units.forEach { it.feed.refreshThermal() }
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
                if (opener.unsettled > 0) quitAfter(OPEN_TIMEOUT_MS)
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
        units.forEach { it.close() }
        recorder.close()
        stopSharedAnalysis()
    }

    private fun quitWhenSettled() {
        if (released && opener.unsettled == 0) quitAfter(CLOSE_CALLBACKS_MS)
    }

    private fun quitAfter(delayMs: Long) {
        thread.quitAfter(delayMs)
        frontThread.quitAfter(delayMs)
    }

    private companion object {
        const val DEFAULT_BITRATE = 6_000_000
        const val DEFAULT_PHOTO_INTERVAL_MS = 3000L

        /** How long both cameras may take to open. */
        const val OPEN_TIMEOUT_MS = 5_000L

        /** How long the camera service may still call back after a close. */
        const val CLOSE_CALLBACKS_MS = 300L
    }
}
