package ni.devotion.duet_media

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Size
import io.flutter.view.TextureRegistry

/**
 * Central coordinator for camera sessions.
 *
 * Manages texture entries, delegates to [SingleCameraSession] or [DualCameraSession],
 * and provides the bridge between the Flutter plugin and the Camera2 API.
 *
 * Events are sent back to Dart via the Pigeon-generated [DuetMediaFlutterApi].
 */
class CameraSessionManager(
    private val textureRegistry: TextureRegistry,
    private val applicationContext: Context,
    val flutterApi: DuetMediaFlutterApi,
) {
    private var activeSession: CameraSession? = null
    private var primarySurfaceProducer: TextureRegistry.SurfaceProducer? = null
    private var secondarySurfaceProducer: TextureRegistry.SurfaceProducer? = null

    // Thermal governor (P3.2): one process-wide PowerManager listener
    // drives the active session's degradation ladder and mirrors rung
    // transitions to Dart as info events. API 29+; older devices (and OEM
    // builds whose thermal service throws) simply run without degradation.
    private var powerManager: PowerManager? = null
    private var thermalListener: PowerManager.OnThermalStatusChangedListener? =
        null

    @Volatile
    private var thermalStatus = 0

    /**
     * False from [close] on: the engine is detaching and FlutterJNI is
     * about to drop its native half, so texture releases that land later
     * go through [EngineSafeRelease]. Written and read on the main thread.
     */
    @Volatile
    private var engineAttached = true

    private val mainHandler = Handler(Looper.getMainLooper())

    /**
     * Reports cameras lost to another client once they are free again.
     * Main-thread confined.
     */
    private val availabilityWatcher = CameraAvailabilityWatcher(
        applicationContext.getSystemService(Context.CAMERA_SERVICE) as? CameraManager,
        mainHandler,
    ) { cameraId -> sendCameraAvailable(cameraId) }

    init {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = applicationContext
                .getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm != null) {
                val listener =
                    PowerManager.OnThermalStatusChangedListener { status ->
                        onThermalStatusChanged(status)
                    }
                try {
                    // Fires immediately with the current status, seeding
                    // [thermalStatus] for sessions created later.
                    pm.addThermalStatusListener(listener)
                    powerManager = pm
                    thermalListener = listener
                } catch (_: Exception) {
                    // Thermal degradation is an optimization, never a
                    // reason to fail plugin attach.
                }
            }
        }
    }

    /** Listener callback (main executor). */
    private fun onThermalStatusChanged(status: Int) {
        val previous = thermalStatus
        thermalStatus = status
        activeSession?.onThermalStatusChanged(status)
        // Mirror LADDER-RUNG transitions to Dart, not every raw status
        // change — none<->light is not actionable for apps.
        val description = ThermalLadder.describe(status)
        if (description != ThermalLadder.describe(previous)) {
            sendCaptureEvent(
                ApiCaptureEvent(
                    type = "info",
                    message = "Thermal $description",
                ),
            )
        }
    }

    /**
     * Engine-detach teardown: unregisters the thermal listener, then
     * disposes any active session. [dispose] alone runs on every
     * disposeCamera and must keep the listener alive for the next
     * session.
     */
    fun close() {
        engineAttached = false
        availabilityWatcher.stop()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            thermalListener?.let { powerManager?.removeThermalStatusListener(it) }
        }
        thermalListener = null
        powerManager = null
        dispose()
    }

    // Current display rotation in degrees (0/90/180/270). Written by the
    // plugin's display listener on the main thread and read by sessions on
    // their camera threads at capture/record start time, so output is
    // oriented for the rotation in effect when the capture begins.
    @Volatile
    var displayRotationDegrees: Int = 0

    // -------------------------------------------------------------------------
    // Public API called from DuetMediaPlugin
    // -------------------------------------------------------------------------

    fun queryDeviceCapabilities(): ApiDeviceCapabilities {
        return DeviceCapabilityChecker.queryCapabilities(applicationContext)
    }

    /**
     * Initialize a camera session using Pigeon types.
     *
     * @param mode Pigeon [ApiCameraMode] describing single/dual and camera IDs
     * @param primaryResolution optional resolution config for the primary camera
     * @param secondaryResolution optional resolution config for the secondary camera (dual only)
     * @return [ApiTextureIds] containing the Flutter texture IDs
     */
    /**
     * Creates texture entries on the current thread (must be main thread).
     *
     * Tears any previous session down asynchronously (P3.1 — the old
     * synchronous path joined the session thread for up to ~2.3 s on the
     * caller), then creates fresh producers on the main thread and fires
     * [onReady] there. Dispatch [initializeSession] to a background
     * thread from [onReady].
     */
    fun prepareTextures(isDual: Boolean, onReady: () -> Unit) {
        dispose {
            // dispose() completes on the main thread — the TextureRegistry
            // contract for createSurfaceProducer.
            primarySurfaceProducer =
                textureRegistry.createSurfaceProducer().apply {
                    setCallback(surfaceLifecycleCallback(isPrimary = true))
                }
            if (isDual) {
                secondarySurfaceProducer =
                    textureRegistry.createSurfaceProducer().apply {
                        setCallback(surfaceLifecycleCallback(isPrimary = false))
                    }
            }
            onReady()
        }
    }

    /**
     * Forwards the producer's Surface lifecycle to whatever session is
     * active when the event fires (the producers outlive session swaps).
     * With Impeller, Flutter destroys the Surface on app background and
     * recreates it on resume; without this the sessions keep targeting the
     * abandoned Surface and the preview stays permanently black. Callbacks
     * arrive on the main thread; sessions hop to their camera threads.
     */
    private fun surfaceLifecycleCallback(isPrimary: Boolean) =
        object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() {
                activeSession?.onPreviewSurfaceAvailable(isPrimary)
            }

            override fun onSurfaceCleanup() {
                activeSession?.onPreviewSurfaceCleanup(isPrimary)
            }
        }

    /** See [CameraSession.perfStats]. */
    fun perfStats(): Map<String, AnalyzerPerfStats> =
        activeSession?.perfStats() ?: emptyMap()

    /** See [CameraSession.setAnalysisSuspended]. */
    fun setAnalysisSuspended(suspended: Boolean) {
        activeSession?.setAnalysisSuspended(suspended)
    }

    /** See [CameraSession.switchCamera]. */
    fun switchCamera(cameraId: String, onResult: (Result<Unit>) -> Unit) {
        val session = activeSession ?: run {
            onResult(
                Result.failure(
                    FlutterError("no_camera", "No active camera session"),
                ),
            )
            return
        }
        session.switchCamera(cameraId, onResult)
    }

    /**
     * Sets up the camera session. Safe to call from a background thread
     * after [prepareTextures] has completed on the main thread.
     */
    fun initializeSession(
        mode: ApiCameraMode,
        primaryResolution: ApiResolutionConfig?,
        secondaryResolution: ApiResolutionConfig?,
        previewEnabled: Boolean = true,
    ): ApiTextureIds {
        return if (mode.type == ApiCameraModeType.DUAL) {
            // Dual keeps its preview targets: both textures exist to be
            // shown, and the composite recorder consumes them.
            initializeDualSession(mode, primaryResolution, secondaryResolution)
        } else {
            initializeSingleSession(
                mode,
                resolutionFromPreset(primaryResolution?.preset ?: ApiResolutionPreset.FHD1080),
                primaryResolution,
                previewEnabled,
            )
        }
    }

    fun startPreview() {
        activeSession?.startPreview()
    }

    fun startRecording(
        outputDirectory: String?,
        videoBitrate: Long?,
        maxDurationMs: Long?,
        audioEnabled: Boolean?,
        videoCodec: String?,
        engine: String?,
        timelapseSpeed: Double?,
        composite: ApiCompositeConfig?,
        background: ApiBackgroundRecordingConfig?,
    ) {
        // The foreground service must be up BEFORE capture starts and
        // while the app is still foreground (API 31+ refuses a
        // camera-type start from the background). If the platform rejects
        // it, fail the call instead of recording something the system
        // kills the moment the user switches away.
        if (background != null) {
            try {
                RecordingForegroundService.start(
                    applicationContext, background, audioEnabled != false,
                ) { reason -> onBackgroundServiceFailed(reason) }
                runOnMain { backgroundServiceRunning = true }
            } catch (e: Exception) {
                throw FlutterError(
                    "background_recording_unavailable",
                    backgroundServiceFailureMessage(e.message),
                )
            }
        }
        val session = activeSession
        if (session == null) {
            stopBackgroundService()
            return
        }
        try {
            session.startRecording(
                outputDirectory, videoBitrate, maxDurationMs, audioEnabled,
                videoCodec, engine, timelapseSpeed, composite,
            )
        } catch (e: Exception) {
            stopBackgroundService()
            throw e
        }
    }

    /**
     * True while the recording foreground service is up, so it is stopped
     * exactly once and only when this plugin started it. Main-thread
     * confined: every writer hops through [runOnMain].
     */
    private var backgroundServiceRunning = false

    /**
     * Tears the keep-alive service down; safe to call from any thread and
     * when the service is not running.
     */
    internal fun stopBackgroundService() {
        runOnMain {
            if (backgroundServiceRunning) {
                backgroundServiceRunning = false
                RecordingForegroundService.stop()
            }
        }
    }

    /**
     * The explicit end-of-recording signal from the active session. Sent
     * once a recording is over or will never start: normal stop, auto-stop,
     * a start that failed or was aborted, device loss and release. This,
     * not the state strings Dart receives, is what retires the keep-alive
     * service. Safe from any thread.
     */
    internal fun onRecordingEnded() {
        stopBackgroundService()
    }

    /**
     * The foreground service could not enter the foreground after it was
     * started. Runs on the main thread. The recording itself is left
     * alone (it keeps working while the app stays in the foreground); Dart
     * learns that it will not survive backgrounding.
     */
    private fun onBackgroundServiceFailed(reason: String) {
        backgroundServiceRunning = false
        sendError(
            "background_recording_unavailable",
            backgroundServiceFailureMessage(reason),
        )
    }

    private fun backgroundServiceFailureMessage(reason: String?): String =
        "Could not start the recording foreground service: " +
            "$reason. The app must declare FOREGROUND_SERVICE " +
            "and (API 34+) FOREGROUND_SERVICE_CAMERA/" +
            "FOREGROUND_SERVICE_MICROPHONE; see the duet_media README."

    fun pauseRecording() {
        activeSession?.pauseRecording()
    }

    fun resumeRecording() {
        activeSession?.resumeRecording()
    }

    fun stopRecording() {
        activeSession?.stopRecording()
    }

    fun stopPreview() {
        activeSession?.stopPreview()
    }

    fun takePicture(
        cameraId: String?,
        jpegQuality: Long?,
        flashMode: String?,
        onResult: (Result<String>) -> Unit,
    ) {
        val session = activeSession
        if (session == null) {
            onResult(Result.failure(IllegalStateException("No active session")))
            return
        }
        session.takePicture(cameraId, jpegQuality, flashMode, onResult)
    }

    fun startAutoCapture(config: ApiAutoCaptureConfig) {
        activeSession?.startAutoCapture(config)
    }

    fun stopAutoCapture() {
        activeSession?.stopAutoCapture()
    }

    /**
     * Starts frame analysis. [onReady] resolves once the session has
     * configured (including the synchronous TFLite model load — see
     * [CameraSession.startFrameAnalysis]); with no active session the call
     * is the historical no-op and resolves success immediately.
     */
    fun startFrameAnalysis(config: ApiFrameAnalysisConfig, onReady: (Result<Unit>) -> Unit) {
        val session = activeSession
        if (session == null) {
            onReady(Result.success(Unit))
            return
        }
        session.startFrameAnalysis(config, flutterApi, onReady)
    }

    fun stopFrameAnalysis() {
        activeSession?.stopFrameAnalysis()
    }

    /**
     * Hot-swaps the detection model on the active session's analyzers
     * (F2.5). Unlike [startFrameAnalysis]'s historical no-session no-op,
     * a swap with nothing to swap is an error the caller wants to know
     * about.
     */
    fun setDetectionModel(modelPath: String, onDone: (Result<Unit>) -> Unit) {
        val session = activeSession
        if (session == null) {
            onDone(
                Result.failure(
                    FlutterError(
                        "no_analysis",
                        "setDetectionModel requires an initialized session " +
                            "with active frame analysis",
                        null,
                    ),
                ),
            )
            return
        }
        session.setDetectionModel(modelPath, onDone)
    }

    fun startStreaming(config: ApiStreamConfig) {
        activeSession?.startStreaming(config)
    }

    fun stopStreaming() {
        activeSession?.stopStreaming()
    }

    // -------------------------------------------------------------------------
    // Capture controls — forwarded to the active session, which dispatches
    // through its camera-handler confinement. Callbacks may be invoked from
    // the camera thread; the plugin hops back to main before Pigeon.
    // -------------------------------------------------------------------------

    fun setTorch(enabled: Boolean, cameraId: String?, onResult: (Result<Unit>) -> Unit) {
        withSession(onResult) { it.setTorch(enabled, cameraId, onResult) }
    }

    fun setExposureOffset(
        offset: Double,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        withSession(onResult) { it.setExposureOffset(offset, cameraId, onResult) }
    }

    fun setFocusMode(mode: String, cameraId: String?, onResult: (Result<Unit>) -> Unit) {
        withSession(onResult) { it.setFocusMode(mode, cameraId, onResult) }
    }

    fun setExposureMode(mode: String, cameraId: String?, onResult: (Result<Unit>) -> Unit) {
        withSession(onResult) { it.setExposureMode(mode, cameraId, onResult) }
    }

    /** Config fps as Int, ignoring non-positive values. */
    private fun fpsOf(config: ApiResolutionConfig?): Int? =
        config?.fps?.toInt()?.takeIf { it > 0 }

    fun setZoom(
        zoom: Double,
        cameraId: String?,
        rampDurationMs: Long?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        withSession(onResult) {
            it.setZoom(zoom, cameraId, rampDurationMs, onResult)
        }
    }

    fun setFocusPoint(
        x: Double?,
        y: Double?,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        withSession(onResult) { it.setFocusPoint(x, y, cameraId, onResult) }
    }

    fun setExposurePoint(
        x: Double?,
        y: Double?,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        withSession(onResult) { it.setExposurePoint(x, y, cameraId, onResult) }
    }

    /** Runs [block] with the active session, or fails [onResult] without one. */
    private inline fun withSession(
        onResult: (Result<Unit>) -> Unit,
        block: (CameraSession) -> Unit,
    ) {
        val session = activeSession
        if (session == null) {
            onResult(
                Result.failure(
                    FlutterError("no_session", "No active camera session"),
                ),
            )
            return
        }
        block(session)
    }

    /**
     * Tears the active session down asynchronously and releases the
     * surface producers once it has finished (P3.1). [onDone] fires on
     * the MAIN thread after both — session resources freed, producers
     * released — so callers can chain re-initialization without ever
     * blocking.
     */
    fun dispose(onDone: () -> Unit = {}) {
        // A disposed session can emit no further state events, so retire
        // the keep-alive here too or the notification outlives the camera.
        stopBackgroundService()
        val session = activeSession
        activeSession = null
        val primary = primarySurfaceProducer
        val secondary = secondarySurfaceProducer
        primarySurfaceProducer = null
        secondarySurfaceProducer = null
        // TextureRegistry APIs (SurfaceProducer.release) are @UiThread-only
        // — Android 16 enforces it. Producer release waits for the session
        // teardown completion: only then has all frame production stopped
        // targeting these surfaces. prepareTextures re-running first is
        // safe because it creates fresh producers rather than reusing
        // these.
        val finishOnMain = {
            runOnMain {
                primary?.let { EngineSafeRelease.run(engineAttached) { it.release() } }
                secondary?.let { EngineSafeRelease.run(engineAttached) { it.release() } }
                onDone()
            }
        }
        if (session != null) {
            session.release { finishOnMain() }
        } else {
            finishOnMain()
        }
    }

    /** Runs [block] on the main thread — inline when already there. */
    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
        } else {
            mainHandler.post(block)
        }
    }

    // -------------------------------------------------------------------------
    // Event helpers — used by camera sessions to send events to Dart
    // -------------------------------------------------------------------------

    fun sendCaptureEvent(event: ApiCaptureEvent) {
        mainHandler.post { flutterApi.onCaptureEvent(event) {} }
    }

    fun sendStateChanged(state: String) {
        if (state == "previewing" || state == "recording") {
            runOnMain { availabilityWatcher.stop() }
        }
        sendCaptureEvent(ApiCaptureEvent(type = "stateChanged", stateName = state))
    }

    /**
     * Sends an error event. [reason] is the [CameraLossReason] of a lost or
     * refused camera; for a camera another client took, the manager also
     * watches [cameraId] and sends `cameraAvailable` once it is free.
     */
    fun sendError(
        code: String,
        message: String,
        cameraId: String? = null,
        reason: String? = null,
    ) {
        if (cameraId != null && CameraLossReason.isContention(reason)) {
            runOnMain { availabilityWatcher.watch(cameraId) }
        }
        sendCaptureEvent(
            ApiCaptureEvent(
                type = "error",
                code = code,
                message = message,
                cameraId = cameraId,
                reason = reason,
            )
        )
    }

    /**
     * Sends the typed error for a camera that was lost or refused with
     * [reason], keeping the established `camera_disconnected` and
     * `camera_error` codes.
     */
    fun sendCameraLost(reason: String, message: String, cameraId: String) {
        sendError(CameraLossReason.errorCode(reason), message, cameraId, reason)
    }

    private fun sendCameraAvailable(cameraId: String) {
        sendCaptureEvent(
            ApiCaptureEvent(
                type = "cameraAvailable",
                cameraId = cameraId,
                message = "Camera $cameraId is available again",
            )
        )
    }

    fun sendVideoFileReady(filePath: String, cameraId: String) {
        sendCaptureEvent(
            ApiCaptureEvent(
                type = "videoFileReady",
                filePath = filePath,
                cameraId = cameraId,
                // Poster frame (F3.5); generated here on the calling
                // (camera) thread — the recording just ended, so tens of
                // milliseconds of retriever work cannot judder anything.
                thumbnailPath = generateVideoThumbnail(filePath),
                hasAudio = RecordedSound.isIn(filePath),
            )
        )
    }

    /**
     * Extracts the recording's first frame into `<video>.thumb.jpg`
     * (F3.5). Null on any failure — the thumbnail is a convenience, never
     * a reason to degrade the videoFileReady event.
     */
    private fun generateVideoThumbnail(videoPath: String): String? = try {
        val retriever = android.media.MediaMetadataRetriever()
        try {
            retriever.setDataSource(videoPath)
            // Diagnostic only: the finalized clip's duration, invaluable
            // for validating timelapse compression from logcat.
            val durationMs = retriever.extractMetadata(
                android.media.MediaMetadataRetriever.METADATA_KEY_DURATION,
            )?.toLongOrNull()
            durationMs?.let {
                android.util.Log.i(
                    "DuetMedia", "finalized $videoPath durationMs=$it",
                )
            }
            // Mid-clip poster: the first frames of a recording are often
            // exposure-settling (and a composite's inset may not have
            // latched yet at t=0) — the middle represents the clip.
            val posterUs = (durationMs ?: 0L) * 1000L / 2L
            val frame = retriever.getFrameAtTime(posterUs)
            if (frame == null) {
                null
            } else {
                val thumbFile = java.io.File("$videoPath.thumb.jpg")
                java.io.FileOutputStream(thumbFile).use { out ->
                    frame.compress(
                        android.graphics.Bitmap.CompressFormat.JPEG, 80, out,
                    )
                }
                frame.recycle()
                thumbFile.absolutePath
            }
        } finally {
            retriever.release()
        }
    } catch (_: Exception) {
        null
    }

    fun sendPhotoCaptured(filePath: String, cameraId: String) {
        sendCaptureEvent(
            ApiCaptureEvent(
                type = "photoCaptured",
                filePath = filePath,
                cameraId = cameraId,
            )
        )
    }

    // -------------------------------------------------------------------------
    // Private helpers
    // -------------------------------------------------------------------------

    private fun initializeSingleSession(
        mode: ApiCameraMode,
        resolution: Size,
        primaryResolution: ApiResolutionConfig?,
        previewEnabled: Boolean = true,
    ): ApiTextureIds {
        val cameraManager =
            applicationContext.getSystemService(Context.CAMERA_SERVICE) as CameraManager

        // Use cameraId from mode if provided, otherwise default to back camera
        val cameraId = mode.cameraId
            ?: findCameraId(cameraManager, CameraCharacteristics.LENS_FACING_BACK)
            ?: cameraManager.cameraIdList.firstOrNull()
            ?: throw IllegalStateException("No cameras available")

        val sensorOrientation = getSensorOrientation(cameraManager, cameraId)

        val producer = primarySurfaceProducer!!
        producer.setSize(resolution.width, resolution.height)

        activeSession = SingleCameraSession(
            context = applicationContext,
            initialCameraId = cameraId,
            surfaceProducer = producer,
            resolution = resolution,
            sessionManager = this,
            targetFps = fpsOf(primaryResolution),
            stabilizationMode = primaryResolution?.stabilization,
            previewEnabled = previewEnabled,
        )
        // Sessions start at status 0; a device already hot at init applies
        // its ladder rung before any analyzer or streamer exists.
        activeSession?.onThermalStatusChanged(thermalStatus)

        return ApiTextureIds(
            primary = producer.id(),
            secondary = null,
            primaryOrientation = sensorOrientation.toLong(),
            primaryWidth = resolution.width.toLong(),
            primaryHeight = resolution.height.toLong(),
        )
    }

    private fun initializeDualSession(
        mode: ApiCameraMode,
        primaryResolution: ApiResolutionConfig?,
        secondaryResolution: ApiResolutionConfig?,
    ): ApiTextureIds {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            throw UnsupportedOperationException("Dual camera requires API 30+")
        }

        // Concurrent camera streams are budgeted far tighter than
        // single-camera ones: clamp BOTH dual streams to the capability
        // checker's dual limit (HD720 if the checker reports nothing better),
        // keeping a lower user-requested preset as-is. DualCameraSession may
        // still step further down at session-configuration time when
        // isSessionConfigurationSupported rejects the planned surfaces.
        val maxDual = DeviceCapabilityChecker.queryCapabilities(applicationContext)
            .maxDualResolution ?: ApiResolutionPreset.HD720
        val primarySize = resolutionFromPreset(
            minPreset(primaryResolution?.preset ?: ApiResolutionPreset.FHD1080, maxDual),
        )
        val secondarySize = resolutionFromPreset(
            minPreset(secondaryResolution?.preset ?: ApiResolutionPreset.HD720, maxDual),
        )

        val cameraManager =
            applicationContext.getSystemService(Context.CAMERA_SERVICE) as CameraManager

        val backId = mode.backCameraId
            ?: findCameraId(cameraManager, CameraCharacteristics.LENS_FACING_BACK)
            ?: throw IllegalStateException("No back camera found")
        val frontId = mode.frontCameraId
            ?: findCameraId(cameraManager, CameraCharacteristics.LENS_FACING_FRONT)
            ?: throw IllegalStateException("No front camera found")

        val primaryProducer = primarySurfaceProducer!!
        val secondaryProducer = secondarySurfaceProducer!!

        primaryProducer.setSize(primarySize.width, primarySize.height)
        secondaryProducer.setSize(secondarySize.width, secondarySize.height)

        activeSession = DualCameraSession(
            context = applicationContext,
            primaryCameraId = backId,
            secondaryCameraId = frontId,
            primarySurfaceProducer = primaryProducer,
            secondarySurfaceProducer = secondaryProducer,
            primaryResolution = primarySize,
            secondaryResolution = secondarySize,
            sessionManager = this,
            primaryTargetFps = fpsOf(primaryResolution),
            primaryStabilization = primaryResolution?.stabilization,
            secondaryTargetFps = fpsOf(secondaryResolution),
            secondaryStabilization = secondaryResolution?.stabilization,
        )
        // Sessions start at status 0; a device already hot at init applies
        // its ladder rung before any analyzer or streamer exists.
        activeSession?.onThermalStatusChanged(thermalStatus)

        val backOrientation = getSensorOrientation(cameraManager, backId)
        val frontOrientation = getSensorOrientation(cameraManager, frontId)

        return ApiTextureIds(
            primary = primaryProducer.id(),
            secondary = secondaryProducer.id(),
            primaryOrientation = backOrientation.toLong(),
            secondaryOrientation = frontOrientation.toLong(),
            primaryWidth = primarySize.width.toLong(),
            primaryHeight = primarySize.height.toLong(),
            secondaryWidth = secondarySize.width.toLong(),
            secondaryHeight = secondarySize.height.toLong(),
        )
    }

    private fun getSensorOrientation(manager: CameraManager, cameraId: String): Int {
        val chars = manager.getCameraCharacteristics(cameraId)
        return chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
    }

    private fun findCameraId(manager: CameraManager, lensFacing: Int): String? {
        for (id in manager.cameraIdList) {
            val characteristics = manager.getCameraCharacteristics(id)
            if (characteristics.get(CameraCharacteristics.LENS_FACING) == lensFacing) {
                return id
            }
        }
        return null
    }

    companion object {
        fun resolutionFromPreset(preset: ApiResolutionPreset): Size = when (preset) {
            ApiResolutionPreset.UHD2160 -> Size(3840, 2160)
            ApiResolutionPreset.FHD1080 -> Size(1920, 1080)
            ApiResolutionPreset.HD720 -> Size(1280, 720)
            ApiResolutionPreset.SD480 -> Size(640, 480)
        }

        /**
         * The smaller (by pixel area) of two presets — used to clamp the
         * dual-camera streams to the device's concurrent-camera limit while
         * honoring a lower user-requested preset.
         */
        fun minPreset(
            requested: ApiResolutionPreset,
            limit: ApiResolutionPreset,
        ): ApiResolutionPreset {
            val requestedArea = resolutionFromPreset(requested)
                .let { it.width.toLong() * it.height }
            val limitArea = resolutionFromPreset(limit)
                .let { it.width.toLong() * it.height }
            return if (requestedArea <= limitArea) requested else limit
        }
    }
}
