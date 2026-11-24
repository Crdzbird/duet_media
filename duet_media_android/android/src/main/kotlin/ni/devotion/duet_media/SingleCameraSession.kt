package ni.devotion.duet_media

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.ImageFormat
import android.hardware.camera2.*
import android.media.Image
import android.media.ImageReader
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.view.Surface
import io.flutter.view.TextureRegistry
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.*

/**
 * Camera2-based single-camera session.
 *
 * Manages one [CameraDevice], preview via [TextureRegistry.SurfaceProducer],
 * recording via [MediaRecorder], and photo capture via [ImageReader].
 *
 * Events are sent to Dart via [CameraSessionManager]'s helper methods which
 * use the Pigeon-generated [DuetMediaFlutterApi].
 *
 * Threading: all mutable session state is confined to the camera handler
 * thread. Public [CameraSession] methods are thin wrappers that hop onto it
 * via [runOnCameraThread]; Camera2 callbacks, reader listeners, recorder
 * listeners, and timers already run there. [release] is the one exception —
 * see its doc.
 */
class SingleCameraSession(
    private val context: Context,
    initialCameraId: String,
    private val surfaceProducer: TextureRegistry.SurfaceProducer,
    private val resolution: Size,
    private val sessionManager: CameraSessionManager,
    private val targetFps: Int? = null,
    private val stabilizationMode: String? = null,
    /**
     * When false the capture session never targets the preview surface
     * (roadmap P5.6), so the ISP produces only the analysis stream. For
     * detection-only sessions that render no preview; the texture is
     * still registered but stays black.
     */
    private val previewEnabled: Boolean = true,
) : CameraSession {

    // Mutable so switchCamera can retarget the session in place; camera-
    // thread-confined like every other session field.
    private var cameraId: String = initialCameraId

    /**
     * Frame rate the encoders declare (F3.2). The configured [targetFps]
     * is what the AE target range pins the sensor to, so recordings must
     * be muxed at the same rate — a 60 fps session written as 30 plays
     * back at half speed. Falls back to 30 when no fps was configured.
     */
    private val recordingFps: Double
        get() = (targetFps ?: DEFAULT_RECORDING_FPS).toDouble()

    // ALL mutable session state below is confined to the camera thread
    // (cameraThread): every public mutator hops onto it via
    // [runOnCameraThread], and Camera2 callbacks, ImageReader listeners,
    // MediaRecorder listeners, and timers already run there — so no field
    // needs @Volatile and check-then-act sequences cannot race.
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    // The active recording engine (P3.4): MediaRecorderEngine by default,
    // MediaCodecRecorder when startRecording selects the experimental
    // engine. Camera-thread confined like all recording state.
    private var recordingEngine: RecordingEngine? = null

    private val cameraThread = HandlerThread("CameraThread-$cameraId").apply { start() }
    private val cameraHandler = Handler(cameraThread.looper)

    private var isRecording = false
    private var isPaused = false
    private var currentOutputPath: String? = null

    // Auto-capture state
    private var autoCaptureRunnable: Runnable? = null
    private var autoCaptureHandler: Handler? = null
    private var autoCaptureFrameCount = 0
    private var autoCaptureFrameInterval = 0

    /**
     * Attached to every repeating request so FRAME_INTERVAL auto-capture
     * can count real frames. Zero per-frame work while the mode is
     * inactive (interval 0). Runs on [cameraHandler] — the confinement
     * thread — so it may touch session state and call [capturePhoto]
     * directly. While a photo is pending the counter HOLDS at the
     * threshold instead of resetting, so the capture fires on the first
     * free frame rather than spamming "already in progress" failures.
     */
    private val repeatingCaptureCallback =
        object : CameraCaptureSession.CaptureCallback() {
            override fun onCaptureCompleted(
                session: CameraCaptureSession,
                request: CaptureRequest,
                result: TotalCaptureResult,
            ) {
                // A pending camera switch resolves on the first completion
                // of the NEW session only — a late completion from the old
                // (closed) session must not resolve it early, or the UI
                // flips its transform while the texture still shows the old
                // camera's frame.
                if (pendingSwitchResult != null && session === captureSession) {
                    cameraHandler.removeCallbacks(switchWatchdog)
                    val callback = pendingSwitchResult
                    pendingSwitchResult = null
                    android.util.Log.i(
                        "DuetMedia",
                        "switch to $cameraId first-frame latency=" +
                            "${SystemClock.elapsedRealtime() - switchStartedMs}ms",
                    )
                    callback?.invoke(Result.success(Unit))
                }

                val interval = autoCaptureFrameInterval
                if (interval <= 0) return
                if (autoCaptureFrameCount < interval) autoCaptureFrameCount++
                if (autoCaptureFrameCount >= interval && pendingPhoto == null) {
                    autoCaptureFrameCount = 0
                    capturePhoto(null, null) { captureResult ->
                        captureResult.exceptionOrNull()?.let {
                            sessionManager.sendError(
                                "auto_capture_error",
                                it.message ?: "Unknown error",
                                cameraId,
                            )
                        }
                    }
                }
            }
        }

    // Frame analysis state. The YUV pipeline is shared with frame
    // streaming: either consumer keeps it alive, and its listener gates
    // each one independently per frame.
    private var yuvPipeline: YuvFramePipeline? = null

    /**
     * YUV pipelines replaced or dropped while a capture session still
     * targeted their surface. They keep draining and are closed once the
     * next session has configured, or on teardown, so a reader is never
     * closed under a live session. Camera-thread confined.
     */
    private val retiredYuvPipelines = mutableListOf<YuvFramePipeline>()
    private var frameAnalyzer: FrameAnalyzer? = null

    // Eco power profile (roadmap P5.2): biases the thermal ladder one
    // rung earlier so cadence is shed while the device is warming
    // rather than after it is hot. Set from the analysis config.
    private var thermalEcoBias = false


    // Frame streaming state (manual or detection-triggered). Consumes the
    // shared YUV pipeline, never a second ImageReader on this camera.
    private var frameStreamer: FrameStreamer? = null

    // Detection-action state. Written by startFrameAnalysis/stopFrameAnalysis
    // and read by detection events — all on the camera thread.
    // Its photoJpegQuality applies only to detection-triggered auto-photos;
    // manual takePicture passes its own quality (null = platform default).
    private var detectionActions: ApiDetectionActionConfig? = null

    // Per-class action overrides (F2.4): winning class id -> its action
    // set; classes without an entry use [detectionActions]. Lifecycle
    // mirrors [detectionActions] exactly.
    private var detectionClassActions: Map<Long, ApiDetectionActionConfig> =
        emptyMap()
    private var detectionStreamConfig: ApiStreamConfig? = null

    // Auto-photo interval gate. When the action config sets photoIntervalMs,
    // detection events inside the interval skip the photo (the event debounce
    // alone gates otherwise — at most one photo per debounced event).
    private var lastAutoPhotoMs = 0L

    // True while a recording started BY DETECTION is in flight. Set before the
    // async session rebuild lands so back-to-back events cannot double-start,
    // and cleared by stopRecording. Manual recordings never set it and are
    // therefore never auto-stopped.
    private var isDetectionRecording = false

    // Auto-stop timer slot shared by detection-triggered recordings (sliding
    // window + hard cap) and manual recordings with maxDurationMs. Lives on
    // cameraHandler; only one recording — manual OR detection — exists at a
    // time, so the single slot is never contended. Detection events reschedule
    // it (extending the window, clamped to the cap) and stopRecording cancels
    // it.
    private val recordingAutoStopRunnable = Runnable { stopRecording() }

    // Start time (elapsedRealtime) of the current detection-triggered
    // recording; anchors the maxRecordingDurationMs hard cap so window
    // extensions can never push the auto-stop past start + cap. Shifted
    // forward by the paused duration on resume so the cap measures recorded
    // time, not wall time.
    private var detectionRecordingStartMs = 0L

    // Pause-aware auto-stop bookkeeping (all camera-thread-confined):
    // pausing a recording must also freeze its auto-stop timer, or a paused
    // recording is killed when the window elapses on the wall clock.
    // [recordingAutoStopAtMs] is the deadline of the currently-armed timer
    // (null when none); on pause the timer is cancelled and the remaining
    // time held in [pausedAutoStopRemainingMs]; on resume it is re-armed
    // with that remainder. [pausedAtMs] timestamps the pause so resume can
    // shift the detection hard-cap anchor.
    private var recordingAutoStopAtMs: Long? = null
    private var pausedAutoStopRemainingMs: Long? = null
    private var pausedAtMs = 0L

    // Persistent JPEG capture target on the live session (no per-shot session
    // teardown). A single in-flight capture at a time; concurrent requests are
    // rejected rather than clobbering the pending callback.
    private var photoReader: ImageReader? = null
    private var pendingPhoto: ((Result<String>) -> Unit)? = null
    private var pendingPhotoPath: String? = null

    // Sensor timestamp of the pending capture (from onCaptureStarted). The
    // JPEG listener matches Image.timestamp against it so a late image from
    // a timed-out earlier capture can never resolve the current one with
    // the wrong frame.
    private var pendingPhotoTimestamp: Long? = null

    /**
     * A JPEG that arrived before its capture's onCaptureStarted. Both are
     * posted to cameraHandler from different camera-service threads, so
     * the image can be dispatched first; measured on a Pixel 7 Pro, that
     * happened in roughly one capture in five right after a session
     * start. Dropping it left the capture to time out. It is held here
     * until onCaptureStarted supplies the timestamp to match it against
     * (see [resolveEarlyPhoto]). Camera-thread confined.
     */
    private var earlyPhotoImage: Image? = null

    /** Closes and forgets a held early JPEG, if any. */
    private fun dropEarlyPhoto() {
        earlyPhotoImage?.close()
        earlyPhotoImage = null
    }

    /**
     * Called from onCaptureStarted once the pending capture's sensor
     * timestamp is known: delivers the held early JPEG when it is this
     * capture's frame, and drops it when it belongs to an earlier one.
     */
    private fun resolveEarlyPhoto(timestamp: Long) {
        val early = earlyPhotoImage ?: return
        earlyPhotoImage = null
        if (early.timestamp == timestamp) deliverPhoto(early) else early.close()
    }

    /**
     * Resolves the pending capture with [image]: writes the JPEG, emits
     * photoCaptured, completes the caller and closes the image.
     */
    private fun deliverPhoto(image: Image) {
        cancelPhotoWatchdog()
        val callback = pendingPhoto
        val path = pendingPhotoPath
        pendingPhoto = null
        pendingPhotoPath = null
        pendingPhotoTimestamp = null
        try {
            if (callback != null && path != null) {
                val buffer = image.planes[0].buffer
                val bytes = ByteArray(buffer.remaining())
                buffer.get(bytes)
                FileOutputStream(File(path)).use { it.write(bytes) }
                sessionManager.sendPhotoCaptured(path, cameraId)
                callback(Result.success(path))
            }
        } catch (e: Exception) {
            callback?.invoke(Result.failure(e))
        } finally {
            image.close()
        }
    }

    // Pending switchCamera result: armed by switchCamera, resolved by the
    // first completed capture on the NEW camera's session — i.e. only once
    // frames from the new camera are demonstrably flowing into the texture.
    // Resolving earlier lets the UI flip its mirror/rotation transform while
    // the texture still shows the old camera's last frame, which renders
    // upside-down for a split second (back and front sensors differ by
    // 180°). Failed by open/configure failures or the watchdog.
    // Camera-thread-confined.
    private var pendingSwitchResult: ((Result<Unit>) -> Unit)? = null

    // Bumped every time a capture session is created and every time the
    // device or session is torn down, so a configuration callback can tell
    // whether it is still the current one.
    //
    // createCaptureSession is asynchronous: its onConfigured/onConfigureFailed
    // land on cameraHandler whenever the HAL finishes, which can be AFTER a
    // switch (or a release) has already closed that device. Everything here
    // is camera-thread confined, so the callback cannot interleave with the
    // teardown — it simply runs after it, holding a session belonging to a
    // camera that no longer exists. Without this guard such a callback
    // overwrote `captureSession` with a dead session and then reported the
    // resulting IllegalStateException to the app as `session_error`, which
    // is how a normal front->back switch produced "Session closed:
    // CameraDevice was already closed" on a Galaxy Tab Active5 Pro.
    //
    // Camera-thread confined, like the rest of this state.
    private var sessionGeneration = 0

    /**
     * Invalidates any capture-session configuration still in flight.
     *
     * Call before/while tearing down the device or session, so a late
     * onConfigured recognizes itself as stale instead of adopting a session
     * on a closed camera.
     */
    private fun invalidateInFlightSessions() {
        sessionGeneration++
    }

    /**
     * Identifies the camera open this session currently wants. Bumped for
     * every openCamera call and by everything that makes an in-flight open
     * unwanted (see [invalidateInFlightOpen]), so the open callbacks can
     * tell whether the device they were handed is still the one to bind.
     *
     * openCamera is asynchronous: onOpened lands on cameraHandler whenever
     * the camera service finishes, which can be after a release, a switch
     * to another camera or a stopPreview. A stale onOpened closes the
     * device it was given instead of adopting it. Camera-thread confined.
     */
    private var openGeneration = 0

    /**
     * True from an openCamera call until its first callback, while that
     * open is still the wanted one. A second startPreview in that window
     * must not open the camera again: two clients of one id evict each
     * other and the loser's callbacks tear the session down.
     * Camera-thread confined.
     */
    private var openInFlight = false

    /**
     * Opens, of any generation, whose first callback has not arrived yet.
     * [release] keeps the camera thread alive until they have settled (or
     * a timeout passes): a device delivered to a dead looper is never
     * handed to anyone and therefore never closed. Camera-thread confined.
     */
    private var unsettledOpens = 0

    /**
     * Set by [release]. A released session opens nothing and adopts
     * nothing. Camera-thread confined.
     */
    private var released = false

    /**
     * Makes any open still in flight unwanted: its onOpened will close the
     * device instead of binding it. Called by release, switchCamera and
     * stopPreview.
     */
    private fun invalidateInFlightOpen() {
        openGeneration++
        openInFlight = false
    }

    /**
     * One open reached its first callback. Lets a released session's
     * camera thread quit once the last outstanding open has been closed,
     * behind the same short delay [release] uses for close callbacks.
     */
    private fun openSettled() {
        unsettledOpens--
        if (released && unsettledOpens == 0) {
            cameraHandler.postDelayed({ cameraThread.quitSafely() }, 300L)
        }
    }

    // elapsedRealtime at switchCamera entry; only read while a switch is
    // pending, for the first-frame latency diagnostic (roadmap P3.5).
    private var switchStartedMs = 0L
    private val switchWatchdog = Runnable {
        pendingSwitchResult?.let {
            pendingSwitchResult = null
            it(
                Result.failure(
                    FlutterError("session_error", "Camera switch timed out"),
                ),
            )
        }
    }

    /** Fails a pending camera switch (device lost, configure failed, ...). */
    private fun failPendingSwitch(code: String, message: String) {
        pendingSwitchResult?.let {
            pendingSwitchResult = null
            cameraHandler.removeCallbacks(switchWatchdog)
            it(Result.failure(FlutterError(code, message)))
        }
    }

    // Recording start is asynchronous (capture-session configuration):
    // these cover the window between startRecording and onConfigured so a
    // second start is rejected instead of leaking the live recorder, and a
    // stop that lands mid-configuration aborts the start instead of being
    // swallowed by the !isRecording early-return (which would leave an
    // unstoppable recording).
    private var recordingStartPending = false
    private var recordingStartAborted = false

    // Watchdog armed alongside each pendingPhoto: if neither the JPEG
    // listener nor onCaptureFailed resolves the capture in time, it fails and
    // clears the pending state so later captures are not rejected forever.
    // Cancelled on every normal resolution path; the identity check inside
    // the runnable makes a missed cancellation harmless.
    private var photoWatchdog: Runnable? = null

    // Capture-control state (torch/zoom/metering regions), camera-thread-
    // confined like everything else. Composed into EVERY repeating request
    // via controlState.applyTo() — the single application point — so the
    // controls survive preview/recording/analysis-surface rebuilds.
    // Created on first use (characteristics lookups belong on the camera
    // thread) and reset by switchCamera — the ranges/regions are
    // per-camera.
    private var controlStateBacking: CameraControlState? = null
    private val controlState: CameraControlState
        get() = controlStateBacking
            ?: CameraControlState(characteristics()).also {
                // Init-config knobs (F1.5/F1.6) apply to every rebuild.
                targetFps?.let(it::setTargetFps)
                it.stabilization = stabilizationMode
                controlStateBacking = it
            }

    // Whether the SurfaceProducer currently has a valid Surface. Flipped by
    // the producer lifecycle callbacks (onPreviewSurfaceCleanup/Available);
    // while false, session (re)builds omit the preview target — with
    // Impeller the Surface is destroyed on app background, and targeting an
    // abandoned Surface kills the whole capture session.
    private var previewSurfaceValid = true

    // The builder behind the CURRENT repeating request (preview or record),
    // stored in onConfigured so live control changes can re-apply the
    // control state and refresh the repeating request without a session
    // rebuild. Camera-thread-confined; stale builders are harmless because
    // refreshRepeatingRequest() checks captureSession first.
    private var repeatingBuilder: CaptureRequest.Builder? = null

    // -------------------------------------------------------------------------
    // CameraSession interface
    // -------------------------------------------------------------------------

    override fun startPreview() {
        runOnCameraThread { startPreviewOnCameraThread() }
    }

    @SuppressLint("MissingPermission")
    private fun startPreviewOnCameraThread() {
        if (released) return
        // Idempotent: a second open would leak the first CameraDevice and can
        // hit "max cameras in use". After stopPreview() the device stays open
        // but the capture session is gone — re-arm it (the rebuild re-attaches
        // the analysis/streaming surface) instead of silently doing nothing.
        if (cameraDevice != null) {
            if (captureSession == null) rebuildPreviewSession()
            return
        }
        if (openInFlight) return
        val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val generation = ++openGeneration
        openInFlight = true
        unsettledOpens++
        var settled = false
        fun settle() {
            if (settled) return
            settled = true
            openSettled()
        }
        try {
            cameraManager.openCamera(cameraId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    settle()
                    if (generation != openGeneration) {
                        camera.close()
                        return
                    }
                    openInFlight = false
                    cameraDevice = camera
                    setupPhotoReader()
                    createPreviewSession()
                }

                override fun onDisconnected(camera: CameraDevice) {
                    settle()
                    handleDeviceLost(
                        camera, generation, CameraLossReason.DISCONNECTED,
                        "Camera disconnected: " +
                            CameraLossReason.describe(CameraLossReason.DISCONNECTED),
                    )
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    settle()
                    val reason = CameraLossReason.fromStateError(error)
                    handleDeviceLost(
                        camera, generation, reason,
                        "Camera error: $error, ${CameraLossReason.describe(reason)}",
                    )
                }
            }, cameraHandler)
        } catch (e: Exception) {
            settle()
            if (generation == openGeneration) openInFlight = false
            val reason = CameraLossReason.fromOpenFailure(e) ?: throw e
            handleOpenRefused(generation, reason)
        }
    }

    /**
     * The camera service refused the open synchronously, for example
     * "disabled by policy" while the app is covered by the keyguard or a
     * screen saver. Reports it like a device lost at open time, then
     * invalidates the open: for some refusals the framework also delivers
     * onError or onDisconnected, which must then only close that device
     * instead of reporting the loss a second time.
     */
    private fun handleOpenRefused(generation: Int, reason: String) {
        handleDeviceLost(
            null, generation, reason,
            "Camera open refused: ${CameraLossReason.describe(reason)}",
        )
        invalidateInFlightOpen()
    }

    /**
     * Full-session teardown for a lost camera device (disconnect or device
     * error, at open time or mid-session). Closing just the device would
     * leave stale captureSession/recordingEngine/analysis state behind; this
     * returns the whole session to the "initialized" state for Dart to
     * re-arm via startPreview().
     *
     * Event order contract:
     *   1. Any salvageable recording finalizes first through the normal
     *      stopRecording path — VideoFileReady fires if the recorder had
     *      data. Its transient "previewing" state event may precede the
     *      events below (the preview rebuild itself no-ops because the
     *      device is already null); the terminal event is authoritative.
     *   2. The error event tells Dart WHY the session died.
     *   3. stateChanged("initialized") — sent last — tells Dart the session
     *      must be re-armed (startPreview) before further use.
     *
     * Runs on [cameraHandler] (Camera2 device callbacks are delivered
     * there); the analyzer's native close stays posted per the analyzer
     * teardown contract.
     *
     * Only the current camera tears the session down: [camera] must be the
     * bound [cameraDevice], or the open identified by [generation] must
     * still be the wanted one and not have bound a device yet (an open
     * that failed). A callback for any other device, such as an open that
     * a switch, a stopPreview or a release has since made unwanted, only
     * closes that device.
     */
    private fun handleDeviceLost(
        camera: CameraDevice?,
        generation: Int,
        reason: String,
        errorMessage: String,
    ) {
        val errorCode = CameraLossReason.errorCode(reason)
        camera?.close()
        val lostBoundDevice = camera != null && camera === cameraDevice
        val lostWantedOpen = cameraDevice == null && generation == openGeneration
        if (!lostBoundDevice && !lostWantedOpen) return
        openInFlight = false
        cameraDevice = null
        invalidateInFlightSessions()
        failPendingSwitch(errorCode, errorMessage)

        if (isRecording) {
            // Normal stop path: finalizes the file and fires VideoFileReady
            // if the recorder had data (stop() throws otherwise and the
            // path is still cleared there).
            stopRecordingOnCameraThread()
        }
        abandonPendingRecordingStart()

        captureSession?.close()
        captureSession = null
        repeatingBuilder = null

        // Stop analyzers/streamers via the normal teardown helpers (the
        // posted-close contract for the analyzer is preserved).
        stopAnalyzer(frameAnalyzer)
        frameAnalyzer = null
        frameStreamer?.stop()
        frameStreamer = null
        yuvPipeline?.close()
        yuvPipeline = null
        closeRetiredYuvPipelines()

        stopAutoCapture()
        cancelRecordingAutoStop()
        isDetectionRecording = false
        detectionActions = null
        detectionClassActions = emptyMap()
        detectionStreamConfig = null

        photoReader?.close()
        photoReader = null
        cancelPhotoWatchdog()
        // Resolve (not drop) any in-flight takePicture so its Dart future
        // never hangs.
        pendingPhoto?.let { callback ->
            pendingPhoto = null
            pendingPhotoPath = null
            pendingPhotoTimestamp = null
            dropEarlyPhoto()
            callback(Result.failure(IllegalStateException("Camera lost: $errorMessage")))
        }

        // Error FIRST (the cause), then the terminal state — see the KDoc.
        sessionManager.sendError(errorCode, errorMessage, cameraId, reason)
        sessionManager.sendStateChanged("initialized")
    }

    override fun startRecording(
        outputDirectory: String?,
        videoBitrate: Long?,
        maxDurationMs: Long?,
        audioEnabled: Boolean?,
        videoCodec: String?,
        engine: String?,
        timelapseSpeed: Double?,
        composite: ApiCompositeConfig?,
    ) {
        if (composite != null) {
            sessionManager.sendError(
                "unsupported",
                "Composite recording requires a dual-camera session",
                cameraId,
            )
            runOnCameraThread {
                if (!isRecording && !recordingStartPending) {
                    sessionManager.onRecordingEnded()
                }
            }
            return
        }
        runOnCameraThread {
            startRecordingOnCameraThread(
                outputDirectory, videoBitrate, maxDurationMs, audioEnabled,
                videoCodec, engine, timelapseSpeed,
            )
        }
    }

    private fun startRecordingOnCameraThread(
        outputDirectory: String?,
        videoBitrate: Long?,
        maxDurationMs: Long?,
        audioEnabled: Boolean?,
        videoCodec: String? = null,
        engine: String? = null,
        timelapseSpeed: Double? = null,
    ) {
        val device = cameraDevice ?: run {
            sessionManager.sendError("no_camera", "Camera not opened", cameraId)
            sessionManager.onRecordingEnded()
            return
        }
        if (isRecording || recordingStartPending) {
            // A second start would overwrite (and leak) the live recorder
            // and orphan the first output file.
            sessionManager.sendError(
                "recording_error", "Recording already in progress", cameraId,
            )
            return
        }
        recordingStartPending = true
        recordingStartAborted = false

        val dir = if (outputDirectory != null) File(outputDirectory) else context.cacheDir
        if (!dir.exists()) dir.mkdirs()

        val timestamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val outputFile = File(dir, "VID_${timestamp}_$cameraId.mp4")
        currentOutputPath = outputFile.absolutePath

        // Timelapse (F3.2) is video-only by nature: sped-up audio is noise
        // (and MediaRecorder's capture-rate path requires no audio source).
        val speed = timelapseSpeed?.takeIf { it > 1.0 }
        try {
            recordingEngine = if (engine == "mediaCodec") {
                // P3.4 spike engine: video-only; an audio request is
                // honored as video-only with a notice rather than failing
                // the recording.
                if (audioEnabled != false && speed == null) {
                    sessionManager.sendCaptureEvent(
                        ApiCaptureEvent(
                            type = "info",
                            message = "mediaCodec engine is video-only " +
                                "(spike): recording without audio",
                            cameraId = cameraId,
                        ),
                    )
                }
                MediaCodecRecorder(
                    outputPath = outputFile.absolutePath,
                    width = resolution.width,
                    height = resolution.height,
                    bitrate = videoBitrate
                        ?.coerceIn(MIN_VIDEO_BITRATE, Int.MAX_VALUE.toLong())
                        ?.toInt()
                        ?: DEFAULT_VIDEO_BITRATE,
                    videoCodec = videoCodec,
                    orientationHintDegrees = captureOrientationDegrees(),
                    timelapseSpeed = speed,
                    frameRate = recordingFps.toInt(),
                )
            } else {
                setupMediaRecorder(
                    outputFile, videoBitrate,
                    recordAudio = audioEnabled != false && speed == null,
                    videoCodec = videoCodec,
                    timelapseSpeed = speed,
                )
            }
            createRecordingSession(device)
            // Manual max-duration auto-stop arms the same timer slot the
            // detection path uses (the detection path always passes null here
            // and arms it itself), so VideoFileReady fires through the normal
            // stopRecording path and a manual stop cancels it.
            maxDurationMs?.let { scheduleRecordingAutoStop(it) }
        } catch (e: Exception) {
            // A throwing prepare()/session build must not leak the prepared
            // recorder or leave stale output state behind.
            recordingStartPending = false
            recordingStartAborted = false
            recordingEngine?.abandonAndRelease()
            recordingEngine = null
            currentOutputPath = null
            sessionManager.sendError("recording_error", "Failed to start recording: ${e.message}", cameraId)
            sessionManager.onRecordingEnded()
        }
    }

    override fun pauseRecording() {
        runOnCameraThread {
            if (!isRecording || isPaused) return@runOnCameraThread
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                recordingEngine?.pause()
                // Freeze the auto-stop: capture the remaining time, then
                // cancel the wall-clock timer so the paused recording is not
                // killed when the window elapses. isPaused is set first so
                // scheduleRecordingAutoStop holds (not arms) from here on.
                pausedAtMs = SystemClock.elapsedRealtime()
                pausedAutoStopRemainingMs = recordingAutoStopAtMs
                    ?.let { (it - pausedAtMs).coerceAtLeast(0L) }
                isPaused = true
                cameraHandler.removeCallbacks(recordingAutoStopRunnable)
                recordingAutoStopAtMs = null
                sessionManager.sendStateChanged("paused")
            } else {
                sessionManager.sendError("unsupported", "Pause requires API 24+", cameraId)
            }
        }
    }

    override fun resumeRecording() {
        runOnCameraThread {
            if (!isRecording || !isPaused) return@runOnCameraThread
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                recordingEngine?.resume()
                isPaused = false
                // Shift the detection hard-cap anchor by the paused duration
                // so the cap measures recorded time, then re-arm the auto-stop
                // with the remainder captured at pause (manual maxDurationMs
                // and detection windows alike).
                val pausedDurationMs = SystemClock.elapsedRealtime() - pausedAtMs
                if (isDetectionRecording) detectionRecordingStartMs += pausedDurationMs
                pausedAutoStopRemainingMs?.let { scheduleRecordingAutoStop(it) }
                pausedAutoStopRemainingMs = null
                sessionManager.sendStateChanged("recording")
            }
        }
    }

    override fun stopRecording() {
        // Runs inline when already on the camera thread (auto-stop timer,
        // MediaRecorder info listener, stopFrameAnalysis) so the stop stays
        // synchronous there; external callers are posted.
        runOnCameraThread { stopRecordingOnCameraThread() }
    }

    private fun stopRecordingOnCameraThread() {
        // Manual stop and detection auto-stop both land here: cancel any
        // pending (or pause-held) auto-stop and clear the detection marker
        // either way.
        cancelRecordingAutoStop()
        isDetectionRecording = false
        if (!isRecording) {
            // A start may still be configuring its capture session; mark it
            // aborted so onConfigured tears it down instead of starting a
            // recording nothing will ever stop.
            if (recordingStartPending) recordingStartAborted = true
            return
        }
        // stopAndRelease reports whether a playable file was finalized —
        // a junk file must not be announced via VideoFileReady below.
        val recorderStopped = recordingEngine?.stopAndRelease() ?: false
        recordingEngine = null
        isRecording = false
        isPaused = false
        sessionManager.onRecordingEnded()

        if (recorderStopped) {
            currentOutputPath?.let { path ->
                sessionManager.sendVideoFileReady(path, cameraId)
            }
        }
        currentOutputPath = null
        sessionManager.sendStateChanged("previewing")

        // Restart preview-only session
        if (yuvPipeline != null) ensureYuvPipeline(rebuild = false)
        createPreviewSession()
    }

    /**
     * Closes the capture session and keeps the device open. An open still
     * in flight is made unwanted (its device is closed on arrival, and the
     * next startPreview opens again), and so is a preview configuration
     * still in flight, so neither can bring the preview back after this
     * returns. Recording configurations are left alone: an in-flight
     * recording start still has to resolve through its own callbacks.
     */
    override fun stopPreview() {
        runOnCameraThread {
            invalidateInFlightOpen()
            failPendingSwitch("session_error", "Preview stopped during camera switch")
            if (!isRecording && !recordingStartPending) invalidateInFlightSessions()
            captureSession?.close()
            captureSession = null
            repeatingBuilder = null
            sessionManager.sendStateChanged("initialized")
        }
    }

    override fun takePicture(
        cameraId: String?,
        jpegQuality: Long?,
        flashMode: String?,
        onResult: (Result<String>) -> Unit,
    ) {
        val posted = runOnCameraThread {
            capturePhoto(
                directory = null,
                jpegQuality = jpegQuality,
                flashMode = flashMode,
                onResult = onResult,
            )
        }
        // A rejected post (camera thread already quit during release) must
        // still resolve the callback — exactly once, since the block never ran.
        if (!posted) {
            onResult(Result.failure(IllegalStateException("Camera session released")))
        }
    }

    /**
     * Still-capture implementation shared by [takePicture] and detection
     * auto-photos. [directory] overrides the default cache photo dir
     * (created if missing); null keeps `cacheDir/photos`. [jpegQuality]
     * (1–100) overrides the platform default JPEG compression; the detection
     * path passes the action config's photoJpegQuality and manual captures
     * pass the host-API value (null = default either way).
     */
    private fun capturePhoto(
        directory: String?,
        jpegQuality: Long? = null,
        flashMode: String? = null,
        onResult: (Result<String>) -> Unit,
    ) {
        val device = cameraDevice
        val session = captureSession
        val reader = photoReader
        if (device == null || session == null || reader == null) {
            onResult(Result.failure(IllegalStateException("Camera not ready")))
            return
        }
        if (pendingPhoto != null) {
            onResult(
                Result.failure(
                    IllegalStateException("A photo capture is already in progress"),
                ),
            )
            return
        }

        val photoDir = if (directory != null) File(directory) else File(context.cacheDir, "photos")
        if (!photoDir.exists()) photoDir.mkdirs()
        val timestamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())
        val photoFile = File(photoDir, "IMG_${timestamp}_${this.cameraId}.jpg")

        pendingPhoto = onResult
        pendingPhotoPath = photoFile.absolutePath
        // Set by onCaptureStarted once this capture's exposure begins; the
        // JPEG listener drops any image whose timestamp does not match.
        pendingPhotoTimestamp = null
        dropEarlyPhoto()

        try {
            // Single still capture into the persistent JPEG target on the
            // already-running session. The repeating preview/record request is
            // untouched, so the preview never freezes.
            val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
            builder.addTarget(reader.surface)
            // Stills must match what the user sees: zoom, torch, and AF/AE
            // metering regions from the live controls (applyTo also picks
            // the AF mode), not the template defaults.
            controlState.applyTo(builder)
            // Computed at capture time so the rotation in effect now — not at
            // session build time — orients the JPEG.
            builder.set(CaptureRequest.JPEG_ORIENTATION, captureOrientationDegrees())
            applyOneShotFlash(builder, flashMode, controlState)
            jpegQuality?.let {
                builder.set(CaptureRequest.JPEG_QUALITY, it.coerceIn(1L, 100L).toByte())
            }
            session.capture(
                builder.build(),
                object : CameraCaptureSession.CaptureCallback() {
                    override fun onCaptureStarted(
                        session: CameraCaptureSession,
                        request: CaptureRequest,
                        timestamp: Long,
                        frameNumber: Long,
                    ) {
                        // Runs on cameraHandler. The JPEG listener matches
                        // Image.timestamp against this so a late image from
                        // an earlier (timed-out) capture cannot resolve
                        // this capture with the wrong frame.
                        if (pendingPhoto === onResult) {
                            pendingPhotoTimestamp = timestamp
                            resolveEarlyPhoto(timestamp)
                        }
                    }

                    override fun onCaptureFailed(
                        session: CameraCaptureSession,
                        request: CaptureRequest,
                        failure: CaptureFailure,
                    ) {
                        // Runs on cameraHandler. Without this the pending
                        // photo would never clear and every later capture
                        // would be rejected as "already in progress".
                        // Identity first: a stale capture's late failure
                        // must not disarm the current capture's watchdog.
                        if (pendingPhoto !== onResult) return
                        cancelPhotoWatchdog()
                        pendingPhoto = null
                        pendingPhotoPath = null
                        pendingPhotoTimestamp = null
                        dropEarlyPhoto()
                        onResult(
                            Result.failure(
                                IllegalStateException(
                                    "Capture failed (reason ${failure.reason})",
                                ),
                            ),
                        )
                    }
                },
                cameraHandler,
            )
            // Watchdog: the camera can drop a request without ever invoking a
            // callback. Identity-checked against this capture's callback so a
            // stale timer can never fail a newer capture.
            val watchdog = Runnable {
                if (pendingPhoto !== onResult) return@Runnable
                pendingPhoto = null
                pendingPhotoPath = null
                pendingPhotoTimestamp = null
                dropEarlyPhoto()
                photoWatchdog = null
                onResult(Result.failure(IllegalStateException("Photo capture timed out")))
            }
            photoWatchdog = watchdog
            cameraHandler.postDelayed(watchdog, PHOTO_CAPTURE_TIMEOUT_MS)
        } catch (e: Exception) {
            pendingPhoto = null
            pendingPhotoPath = null
            pendingPhotoTimestamp = null
            dropEarlyPhoto()
            onResult(Result.failure(e))
        }
    }

    override fun startAutoCapture(config: ApiAutoCaptureConfig) {
        runOnCameraThread {
            stopAutoCapture()

            val intervalMs = config.intervalMs ?: 3000L

            if (config.type == ApiAutoCaptureType.TIMED) {
                autoCaptureHandler = Handler(cameraThread.looper)
                val runnable = object : Runnable {
                    override fun run() {
                        takePicture(null, null, null) { result ->
                            result.exceptionOrNull()?.let {
                                sessionManager.sendError(
                                    "auto_capture_error",
                                    it.message ?: "Unknown error",
                                    cameraId,
                                )
                            }
                        }
                        autoCaptureHandler?.postDelayed(this, intervalMs)
                    }
                }
                autoCaptureRunnable = runnable
                autoCaptureHandler?.postDelayed(runnable, intervalMs)
            } else if (config.type == ApiAutoCaptureType.FRAME_INTERVAL) {
                // Counted by repeatingCaptureCallback on every completed
                // repeating-request frame; a photo fires each N frames.
                autoCaptureFrameInterval =
                    (config.frameCount ?: 30L).toInt().coerceAtLeast(1)
                autoCaptureFrameCount = 0
            }

            sessionManager.sendStateChanged("autoCapturing")
        }
    }

    override fun stopAutoCapture() {
        runOnCameraThread {
            autoCaptureRunnable?.let { autoCaptureHandler?.removeCallbacks(it) }
            autoCaptureRunnable = null
            autoCaptureHandler = null
            autoCaptureFrameCount = 0
            autoCaptureFrameInterval = 0
        }
    }

    override fun startFrameAnalysis(
        config: ApiFrameAnalysisConfig,
        flutterApi: DuetMediaFlutterApi,
        onReady: (Result<Unit>) -> Unit,
    ) {
        thermalEcoBias = config.powerProfile == "eco"
        // The TFLite model load happens synchronously inside
        // FrameAnalyzer.configure on the camera thread, so completion is
        // cheap to surface: onReady resolves right after the configure
        // returns, failing when a configured model did not load (the
        // model_load_failed error event still fires for event listeners).
        val posted = runOnCameraThread {
            val result = try {
                startFrameAnalysisOnCameraThread(config, flutterApi)
            } catch (e: Exception) {
                Result.failure(e)
            }
            onReady(result)
        }
        if (!posted) {
            onReady(Result.failure(IllegalStateException("Camera session released")))
        }
    }

    private fun startFrameAnalysisOnCameraThread(
        config: ApiFrameAnalysisConfig,
        flutterApi: DuetMediaFlutterApi,
    ): Result<Unit> {
        stopAnalyzer(frameAnalyzer)
        frameAnalyzer = null

        // Analysis only runs when this camera's lens matches the configured
        // target (default back; `both` always matches). On a mismatch the
        // analyzer is simply not created — streaming is unaffected because a
        // streamer creates the shared YUV reader itself when started. This
        // is a documented no-op, so the caller still resolves success.
        val lens = lensDirection()
        val targetMatches = when (config.camera ?: ApiDetectionCamera.BACK) {
            ApiDetectionCamera.BOTH -> true
            ApiDetectionCamera.BACK -> lens == ApiLensDirection.BACK
            ApiDetectionCamera.FRONT -> lens == ApiLensDirection.FRONT
        }
        if (!targetMatches) {
            releaseYuvPipelineIfIdle()
            return Result.success(Unit)
        }

        detectionActions = config.actions
        detectionClassActions = config.classActions
            ?.associate { it.classId to it.actions } ?: emptyMap()
        detectionStreamConfig = config.stream
        lastAutoPhotoMs = 0L

        // The model loads asynchronously on the analyzer's worker thread
        // (a synchronous load would freeze preview callbacks for hundreds
        // of milliseconds), so a bad model no longer fails this call — it
        // degrades to motion-only and surfaces as a `model_load_failed`
        // error event. Detection events arrive on the worker thread; the
        // handler needs camera-thread confinement, so it is posted.
        val analyzer = FrameAnalyzer(
            flutterApi, cameraId, lens,
            onDetectionEvent = { classId ->
                runOnCameraThread { handleDetectionEvent(classId) }
            },
            onModelLoadError = { message ->
                sessionManager.sendError("model_load_failed", message, cameraId)
            },
        )
        analyzer.configure(config)
        analyzer.thermalSkipMultiplier =
            ThermalLadder.analysisSkipMultiplier(thermalStatus, thermalEcoBias)
        frameAnalyzer = analyzer

        ensureYuvPipeline()
        return Result.success(Unit)
    }

    // Thermal degradation (P3.2): the last applied PowerManager thermal
    // status. Camera-thread confined; late-created analyzers/streamers
    // inherit it at creation.
    private var thermalStatus = 0

    override fun onThermalStatusChanged(status: Int) {
        runOnCameraThread { applyThermalStatusOnCameraThread(status) }
    }

    /** Applies the [ThermalLadder] for [status]. Camera thread only. */
    private fun applyThermalStatusOnCameraThread(status: Int) {
        if (status == thermalStatus) return
        thermalStatus = status
        frameAnalyzer?.thermalSkipMultiplier =
            ThermalLadder.analysisSkipMultiplier(status, thermalEcoBias)
        frameStreamer?.thermalIntervalMultiplier =
            ThermalLadder.streamIntervalMultiplier(status, thermalEcoBias)
        if (ThermalLadder.isEmergency(status)) {
            // Finalize an in-flight recording FIRST (mirrors the iOS
            // system-pressure handler): stopping the session around an open
            // recorder would strand the file without a videoFileReady — and
            // the already-written footage is exactly what the user wants
            // from a thermal kill.
            if (isRecording) stopRecording()
            stopFrameAnalysis()
            stopStreaming()
        }
    }

    override fun setDetectionModel(
        modelPath: String,
        onDone: (Result<Unit>) -> Unit,
    ) {
        runOnCameraThread {
            val analyzer = frameAnalyzer
            if (analyzer == null) {
                onDone(
                    Result.failure(
                        FlutterError(
                            "no_analysis",
                            "setDetectionModel requires active frame analysis",
                            null,
                        ),
                    ),
                )
                return@runOnCameraThread
            }
            analyzer.setModel(modelPath) { loaded, error ->
                onDone(
                    if (loaded) {
                        Result.success(Unit)
                    } else {
                        Result.failure(
                            FlutterError("model_load_failed", error, null),
                        )
                    },
                )
            }
        }
    }

    override fun setAnalysisSuspended(suspended: Boolean) {
        frameAnalyzer?.suspended = suspended
    }

    override fun stopFrameAnalysis() {
        runOnCameraThread {
            stopAnalyzer(frameAnalyzer)
            frameAnalyzer = null

            // With analysis gone there is no detection left to extend the auto-stop
            // window, so a timed detection-triggered recording stops now — through
            // the normal stopRecording path, so VideoFileReady still fires (and the
            // shared timer is cancelled there). A null-duration detection recording
            // keeps its documented "record until stopRecording()" contract and is
            // left running — including any armed maxRecordingDurationMs cap, which
            // is a hard limit independent of further detections. The timer is never
            // cancelled unconditionally here: a manual recording's maxDurationMs
            // auto-stop shares the slot and must survive analysis teardown.
            if (isDetectionRecording && detectionActions?.recordingDurationMs != null) {
                stopRecording()
            }
            detectionActions = null
            detectionClassActions = emptyMap()
            detectionStreamConfig = null

            // Keep the YUV reader alive if a streamer still consumes it.
            releaseYuvPipelineIfIdle()
        }
    }

    override fun startStreaming(config: ApiStreamConfig) {
        runOnCameraThread {
            // Honor the manual camera selection: a single session owns one
            // camera, so a mismatching target (and != BOTH) is reported
            // instead of silently streaming the wrong lens.
            val lens = lensDirection()
            val matches = when (config.camera ?: ApiDetectionCamera.BACK) {
                ApiDetectionCamera.BOTH -> true
                ApiDetectionCamera.BACK -> lens == ApiLensDirection.BACK
                ApiDetectionCamera.FRONT -> lens == ApiLensDirection.FRONT
            }
            if (!matches) {
                sessionManager.sendError(
                    "stream_camera_unavailable",
                    "Requested stream camera ${config.camera} does not match the active camera",
                    cameraId,
                )
                return@runOnCameraThread
            }
            startStreamer(config, defaultDurationMs = null)
        }
    }

    override fun stopStreaming() {
        runOnCameraThread {
            val streamer = frameStreamer ?: return@runOnCameraThread
            frameStreamer = null
            streamer.stop()
            releaseYuvPipelineIfIdle()
        }
    }

    override fun perfStats(): Map<String, AnalyzerPerfStats> {
        // cameraId is camera-thread-confined; this read is a stats-only
        // benign race (worst case the map key lags one switch).
        val analyzer = frameAnalyzer ?: return emptyMap()
        return mapOf(cameraId to analyzer.perfStats())
    }

    override fun switchCamera(cameraId: String, onResult: (Result<Unit>) -> Unit) {
        val posted = runOnCameraThread {
            if (released) {
                onResult(
                    Result.failure(
                        FlutterError("session_error", "Camera session released"),
                    ),
                )
                return@runOnCameraThread
            }
            if (isRecording || recordingStartPending) {
                onResult(
                    Result.failure(
                        FlutterError(
                            "unsupported", "Cannot switch cameras while recording",
                        ),
                    ),
                )
                return@runOnCameraThread
            }
            if (cameraId == this.cameraId) {
                onResult(Result.success(Unit))
                return@runOnCameraThread
            }
            switchStartedMs = SystemClock.elapsedRealtime()
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            if (cameraId !in cm.cameraIdList) {
                onResult(
                    Result.failure(
                        FlutterError("no_camera", "Unknown cameraId: $cameraId"),
                    ),
                )
                return@runOnCameraThread
            }

            val wasPreviewing = cameraDevice != null || openInFlight

            failPendingSwitch(
                "session_error", "Camera switch superseded by a newer switch",
            )

            // Lens-specific consumers stop: the analyzer stamps results with
            // the old lens/camera id and the streamer tags frames with it.
            // Both run inline (we are on the camera thread).
            stopFrameAnalysis()
            stopStreaming()

            // Tear down everything device-scoped; the SurfaceProducer and
            // its texture are the whole point of switching in place — they
            // survive untouched. Sequential close-then-open is deliberate:
            // a warm-open variant (open the new device before the old
            // teardown) was prototyped and measured on Pixel 7 Pro with no
            // win — the switch cost is HAL-side stream teardown/bring-up,
            // not camera-thread serialization (see
            // baselines/pixel-7-pro.md, P3.5).
            // Any session still configuring on the outgoing camera is now
            // irrelevant — its onConfigured lands after this teardown.
            invalidateInFlightOpen()
            invalidateInFlightSessions()
            captureSession?.close()
            captureSession = null
            repeatingBuilder = null
            photoReader?.close()
            photoReader = null
            cameraDevice?.close()
            cameraDevice = null

            this.cameraId = cameraId
            // Zoom ranges, flash availability, and metering limits are
            // per-camera: rebuild the control state for the new one.
            controlStateBacking = null

            if (wasPreviewing) {
                // Resolve only once the new camera's frames flow (first
                // onCaptureCompleted of the new session) so callers can
                // safely swap their mirror/rotation transform on completion
                // without ever transforming a stale old-camera frame.
                pendingSwitchResult = onResult
                cameraHandler.postDelayed(switchWatchdog, SWITCH_TIMEOUT_MS)
                startPreviewOnCameraThread()
            } else {
                // No preview running: nothing will produce frames, resolve
                // now — the retargeted session opens on the next
                // startPreview.
                onResult(Result.success(Unit))
            }
        }
        if (!posted) {
            onResult(
                Result.failure(
                    FlutterError("session_error", "Camera session released"),
                ),
            )
        }
    }

    override fun onPreviewSurfaceAvailable(isPrimary: Boolean) {
        runOnCameraThread {
            previewSurfaceValid = true
            if (cameraDevice == null) return@runOnCameraThread
            // Recording-aware: re-attaches the preview target to whichever
            // session type is live.
            rebuildPreviewSession()
        }
    }

    override fun onPreviewSurfaceCleanup(isPrimary: Boolean) {
        runOnCameraThread {
            previewSurfaceValid = false
            if (cameraDevice == null) return@runOnCameraThread
            // Rebuild without the preview target: a live recording keeps
            // encoding; a plain preview tears down until the surface is
            // back. Either way the abandoned Surface is never targeted.
            rebuildPreviewSession()
        }
    }

    // -------------------------------------------------------------------------
    // Capture controls (torch / zoom / focus / exposure)
    // -------------------------------------------------------------------------

    override fun setTorch(
        enabled: Boolean,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) {
            if (!controlState.hasFlashUnit) {
                onResult(
                    Result.failure(
                        FlutterError(
                            "torch_unavailable",
                            "Camera ${this.cameraId} has no flash unit",
                        ),
                    ),
                )
                return@dispatchControl
            }
            controlState.torchEnabled = enabled
            onResult(refreshRepeatingRequest())
        }
    }

    override fun setZoom(
        zoom: Double,
        cameraId: String?,
        rampDurationMs: Long?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) {
            if (rampDurationMs == null || rampDurationMs <= 0) {
                zoomRampGeneration++ // an instant set cancels any ramp
                controlState.setZoom(zoom)
                onResult(refreshRepeatingRequest())
            } else {
                startZoomRamp(zoom, rampDurationMs)
                onResult(Result.success(Unit))
            }
        }
    }

    // Smooth zoom (F1.2): stepped CONTROL_ZOOM_RATIO interpolation on the
    // camera handler. A newer setZoom (ramped or instant) bumps the
    // generation, orphaning in-flight steps. Camera-thread confined.
    private var zoomRampGeneration = 0

    /** Camera thread only. */
    private fun startZoomRamp(target: Double, durationMs: Long) {
        val generation = ++zoomRampGeneration
        val from = controlState.currentZoom.toDouble()
        val steps =
            (durationMs / ZOOM_RAMP_STEP_MS).coerceIn(1L, 120L).toInt()
        fun step(i: Int) {
            if (generation != zoomRampGeneration) return
            val t = i / steps.toDouble()
            controlState.setZoom(from + (target - from) * t)
            refreshRepeatingRequest()
            if (i < steps) {
                cameraHandler.postDelayed({ step(i + 1) }, ZOOM_RAMP_STEP_MS)
            }
        }
        step(1)
    }

    override fun setExposureOffset(
        offset: Double,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) {
            controlState.setExposureOffset(offset)
            onResult(refreshRepeatingRequest())
        }
    }

    override fun setFocusMode(
        mode: String,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) {
            controlState.afLocked = mode == "locked"
            onResult(refreshRepeatingRequest())
        }
    }

    override fun setExposureMode(
        mode: String,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) {
            controlState.aeLocked = mode == "locked"
            onResult(refreshRepeatingRequest())
        }
    }

    override fun setFocusPoint(
        x: Double?,
        y: Double?,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) {
            if (x == null || y == null) {
                // Reset: clear regions, back to continuous auto-focus.
                controlState.afRegions = null
                onResult(refreshRepeatingRequest())
                return@dispatchControl
            }
            val region = controlState.meteringRectangle(
                x, y, sessionManager.displayRotationDegrees,
            )
            if (region == null) {
                onResult(
                    Result.failure(
                        FlutterError(
                            "focus_unsupported",
                            "Camera ${this.cameraId} reports no active array size",
                        ),
                    ),
                )
                return@dispatchControl
            }
            controlState.afRegions = arrayOf(region)
            val refreshed = refreshRepeatingRequest()
            if (refreshed.isSuccess) triggerAfScan()
            onResult(refreshed)
        }
    }

    override fun setExposurePoint(
        x: Double?,
        y: Double?,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) {
            if (x == null || y == null) {
                controlState.aeRegions = null
                onResult(refreshRepeatingRequest())
                return@dispatchControl
            }
            val region = controlState.meteringRectangle(
                x, y, sessionManager.displayRotationDegrees,
            )
            if (region == null) {
                onResult(
                    Result.failure(
                        FlutterError(
                            "exposure_unsupported",
                            "Camera ${this.cameraId} reports no active array size",
                        ),
                    ),
                )
                return@dispatchControl
            }
            controlState.aeRegions = arrayOf(region)
            onResult(refreshRepeatingRequest())
        }
    }

    /**
     * Shared dispatch for the capture-control methods: validates the target
     * (this session owns ONE camera, so [cameraId] must be null or match)
     * and hops onto the camera thread. [block] must resolve [onResult]
     * exactly once; a thrown exception before it resolves is converted into
     * a failure here. A rejected post (session released) also resolves.
     */
    private fun dispatchControl(
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
        block: () -> Unit,
    ) {
        if (cameraId != null && cameraId != this.cameraId) {
            onResult(
                Result.failure(
                    FlutterError(
                        "invalid_camera_id",
                        "Camera $cameraId is not part of this session " +
                            "(active: ${this.cameraId})",
                    ),
                ),
            )
            return
        }
        val posted = runOnCameraThread {
            try {
                block()
            } catch (e: Exception) {
                onResult(Result.failure(e))
            }
        }
        if (!posted) {
            onResult(Result.failure(IllegalStateException("Camera session released")))
        }
    }

    /**
     * Re-applies the stored control state to the live repeating request.
     * Success when no repeating request is live yet — the state is then
     * picked up by the next session (re)build, which also runs
     * [CameraControlState.applyTo]. Camera-thread-confined.
     */
    private fun refreshRepeatingRequest(): Result<Unit> {
        val session = captureSession ?: return Result.success(Unit)
        val builder = repeatingBuilder ?: return Result.success(Unit)
        return try {
            controlState.applyTo(builder)
            session.setRepeatingRequest(
                builder.build(), repeatingCaptureCallback, cameraHandler,
            )
            Result.success(Unit)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    /**
     * Fires a one-shot AF_TRIGGER_START capture from the live repeating
     * builder so AF_MODE_AUTO actually scans the freshly set regions; the
     * trigger key is reset to IDLE immediately so later repeating rebuilds
     * never re-trigger. Best-effort: a failed trigger only delays refocus,
     * the regions themselves are already applied.
     */
    private fun triggerAfScan() {
        val session = captureSession ?: return
        val builder = repeatingBuilder ?: return
        try {
            builder.set(
                CaptureRequest.CONTROL_AF_TRIGGER,
                CameraMetadata.CONTROL_AF_TRIGGER_START,
            )
            session.capture(builder.build(), null, cameraHandler)
        } catch (_: Exception) {
            // Regions are applied; only the scan kick failed.
        } finally {
            builder.set(
                CaptureRequest.CONTROL_AF_TRIGGER,
                CameraMetadata.CONTROL_AF_TRIGGER_IDLE,
            )
        }
    }

    override fun release(onReleased: () -> Unit) {
        // Fully async (P3.1): the teardown is posted onto the camera thread
        // — so it can never race in-flight camera work — and [onReleased]
        // fires there once it completes (cameraDevice.close() has returned,
        // so reopening the id is as safe as it was behind the old join).
        // The caller is never blocked: the historical join(2000) + 300 ms
        // quit delay ran on the MAIN thread during re-init (createTextures
        // -> dispose), freezing the UI for the whole mode switch.
        //
        // Camera2 delivers close callbacks to cameraHandler asynchronously.
        // The quit is posted delayed and behind them so the looper drains
        // those callbacks first (calling quitSafely() immediately can drop
        // a late callback — "sending message to a dead thread"); the thread
        // then dies on its own, unjoined.
        val posted = runOnCameraThread {
            try {
                releaseOnCameraThread()
            } finally {
                cameraHandler.postDelayed(
                    { cameraThread.quitSafely() },
                    if (unsettledOpens > 0) OPEN_SETTLE_TIMEOUT_MS else 300L,
                )
                onReleased()
            }
        }
        // A dead looper (already released) means there is nothing left to
        // tear down — complete immediately rather than never.
        if (!posted) onReleased()
    }

    /**
     * The body of [release], confined to the camera thread. Marks the
     * session released and makes any open still in flight unwanted, so a
     * device that arrives afterwards is closed rather than bound.
     */
    private fun releaseOnCameraThread() {
        released = true
        invalidateInFlightOpen()
        stopAutoCapture()
        cancelRecordingAutoStop()
        isDetectionRecording = false
        detectionActions = null
        detectionClassActions = emptyMap()
        detectionStreamConfig = null
        stopAnalyzer(frameAnalyzer)
        frameAnalyzer = null
        frameStreamer?.stop()
        frameStreamer = null
        yuvPipeline?.close()
        yuvPipeline = null
        closeRetiredYuvPipelines()
        if (isRecording) {
            try {
                recordingEngine?.stopAndRelease()
            } catch (_: Exception) {
            }
            recordingEngine = null
            isRecording = false
            sessionManager.onRecordingEnded()
        }
        abandonPendingRecordingStart()
        captureSession?.close()
        captureSession = null
        repeatingBuilder = null
        photoReader?.close()
        photoReader = null
        cancelPhotoWatchdog()
        pendingPhoto = null
        pendingPhotoPath = null
        pendingPhotoTimestamp = null
        dropEarlyPhoto()
        failPendingSwitch("session_error", "Session released")
        invalidateInFlightSessions()
        cameraDevice?.close()
        cameraDevice = null
    }

    // -------------------------------------------------------------------------
    // Private helpers
    // -------------------------------------------------------------------------

    /**
     * Confinement helper: runs [block] on the camera thread. Executes inline
     * when already on it — timer runnables, reader listeners, and Camera2
     * callbacks land here, and e.g. an auto-stop-triggered [stopRecording]
     * must stay synchronous rather than be re-posted (which could reorder it
     * behind later work). Otherwise posts to [cameraHandler], catching
     * exceptions there and reporting them through the event channel (they
     * used to surface via the plugin executor's catch). Returns false when
     * the post was rejected because the camera thread already quit (session
     * released); callers holding a completion callback must then fail it
     * inline.
     */
    private fun runOnCameraThread(block: () -> Unit): Boolean {
        if (Looper.myLooper() == cameraHandler.looper) {
            block()
            return true
        }
        return cameraHandler.post {
            try {
                block()
            } catch (e: Exception) {
                sessionManager.sendError(
                    "operation_error",
                    e.message ?: "Unknown error",
                    cameraId,
                )
            }
        }
    }

    /**
     * Executes every enabled detection action for one debounced detection
     * event. Runs on the camera callback thread ([cameraHandler]) via
     * [FrameAnalyzer]'s event callback. The winning [classId] picks its
     * per-class action override when one exists (F2.4); otherwise the
     * config-level default set applies.
     */
    private fun handleDetectionEvent(classId: Long) {
        val actions =
            detectionClassActions[classId] ?: detectionActions ?: return

        if (actions.takePhoto == true) {
            // photoIntervalMs gates photo cadence below the event debounce;
            // when unset, every debounced event may capture (unchanged).
            val interval = actions.photoIntervalMs
            val now = SystemClock.elapsedRealtime()
            if (interval == null || now - lastAutoPhotoMs >= interval) {
                lastAutoPhotoMs = now
                capturePhoto(actions.photoOutputDirectory, actions.photoJpegQuality) {}
            }
        }

        if (actions.startRecording == true) {
            if (isDetectionRecording) {
                // Recording we started: each new detection extends the window
                // (clamped to the hard cap).
                scheduleDetectionRecordingAutoStop(actions)
            } else if (!isRecording) {
                isDetectionRecording = true
                detectionRecordingStartMs = SystemClock.elapsedRealtime()
                // audioEnabled = null keeps audio on for detection-triggered
                // recordings (the action config carries no audio toggle).
                startRecording(actions.videoOutputDirectory, actions.videoBitrate, null, null)
                scheduleDetectionRecordingAutoStop(actions)
            }
            // A recording started manually is left alone — never auto-stopped.
        }

        if (actions.startStreaming == true) {
            val streamer = frameStreamer
            if (streamer != null && streamer.isStreaming) {
                // Each debounced re-detection extends the auto-stop.
                streamer.extend()
            } else {
                startStreamer(
                    detectionStreamConfig,
                    FrameStreamer.DETECTION_STREAM_DURATION_MS,
                )
            }
        }
    }

    /**
     * (Re)arms the shared recording auto-stop slot on [cameraHandler] to fire
     * in [delayMs]. Used directly by manual recordings (maxDurationMs) and via
     * [scheduleDetectionRecordingAutoStop] by detection recordings. A null
     * delay arms nothing (any stale timer is still cancelled). While the
     * recording is paused the delay is held as the resume remainder instead
     * of arming a wall-clock timer — a detection event landing mid-pause
     * must not schedule a stop that kills the paused recording.
     */
    private fun scheduleRecordingAutoStop(delayMs: Long?) {
        cameraHandler.removeCallbacks(recordingAutoStopRunnable)
        if (isPaused) {
            recordingAutoStopAtMs = null
            pausedAutoStopRemainingMs = delayMs
            return
        }
        recordingAutoStopAtMs = delayMs?.let { SystemClock.elapsedRealtime() + it }
        delayMs?.let { cameraHandler.postDelayed(recordingAutoStopRunnable, it) }
    }

    /** Cancels any armed or pause-held recording auto-stop. */
    private fun cancelRecordingAutoStop() {
        cameraHandler.removeCallbacks(recordingAutoStopRunnable)
        recordingAutoStopAtMs = null
        pausedAutoStopRemainingMs = null
    }

    /**
     * (Re)arms the auto-stop for a detection-triggered recording. Each call
     * extends the sliding [ApiDetectionActionConfig.recordingDurationMs]
     * window, clamped so the stop can never land later than
     * `start + maxRecordingDurationMs` (the hard cap). With only the cap set
     * the cap itself is armed; with neither, no timer (record until
     * stopRecording()).
     */
    private fun scheduleDetectionRecordingAutoStop(actions: ApiDetectionActionConfig) {
        val now = SystemClock.elapsedRealtime()
        val windowEnd = actions.recordingDurationMs?.let { now + it }
        val capEnd = actions.maxRecordingDurationMs?.let { detectionRecordingStartMs + it }
        val stopAt = listOfNotNull(windowEnd, capEnd).minOrNull()
        scheduleRecordingAutoStop(stopAt?.let { (it - now).coerceAtLeast(0L) })
    }

    /**
     * Starts (or reconfigures) the [FrameStreamer] and makes sure the shared
     * YUV pipeline feeds it at the size its live request needs.
     */
    private fun startStreamer(config: ApiStreamConfig?, defaultDurationMs: Long?) {
        val existing = frameStreamer
        if (existing != null) {
            existing.start(config, defaultDurationMs)
            ensureYuvPipeline(allowShrink = !(isRecording || recordingStartPending))
            return
        }
        val streamer = FrameStreamer(
            flutterApi = sessionManager.flutterApi,
            cameraId = cameraId,
            rotationDegrees = sensorOrientation(),
            timerHandler = cameraHandler,
            onAutoStop = {
                // Runs on cameraHandler once durationMs elapses without a
                // re-detection extending the window.
                frameStreamer = null
                releaseYuvPipelineIfIdle()
            },
        )
        streamer.thermalIntervalMultiplier =
            ThermalLadder.streamIntervalMultiplier(thermalStatus, thermalEcoBias)
        streamer.start(config, defaultDurationMs)
        frameStreamer = streamer
        ensureYuvPipeline(allowShrink = !(isRecording || recordingStartPending))
    }

    /**
     * Makes sure the shared [YuvFramePipeline] exists at the size its
     * consumers need (the original 320x240 unless a live request asks for
     * more) and rebuilds the capture session when the reader is created or
     * replaced. Reconfiguring a consumer at the same size needs no rebuild:
     * the listener reads the consumer fields live.
     *
     * [allowShrink] false keeps a bigger reader than needed, so a stream
     * stopping or shrinking during a recording never costs the recording a
     * session reconfiguration; the reader shrinks when the recording stops.
     * [rebuild] false leaves the session rebuild to the caller.
     */
    private fun ensureYuvPipeline(allowShrink: Boolean = true, rebuild: Boolean = true) {
        val wanted = YuvFramePipeline.sourceSizeFor(
            characteristics(),
            frameStreamer?.liveRequest,
            PixelSize(resolution.width, resolution.height),
            dual = false,
        )
        val current = yuvPipeline
        if (current != null && current.size == wanted) return
        if (current != null && !allowShrink && current.size.area >= wanted.area) return
        current?.let(::retireYuvPipeline)
        yuvPipeline = YuvFramePipeline(wanted, cameraHandler, { frameAnalyzer }, { frameStreamer })
        if (rebuild) rebuildAfterPipelineChange()
    }

    /**
     * Closes the shared YUV pipeline and rebuilds the session once neither
     * the analyzer nor a streamer consumes it; otherwise lets it shrink back
     * to what the remaining consumer needs, unless a recording is running.
     */
    private fun releaseYuvPipelineIfIdle() {
        if (frameAnalyzer != null || frameStreamer != null) {
            if (yuvPipeline != null) ensureYuvPipeline(allowShrink = !(isRecording || recordingStartPending))
            return
        }
        val pipeline = yuvPipeline ?: return
        yuvPipeline = null
        retireYuvPipeline(pipeline)
        rebuildAfterPipelineChange()
    }

    /**
     * Keeps [pipeline] draining until the session that still targets its
     * surface has been replaced; [closeRetiredYuvPipelines] closes it then.
     */
    private fun retireYuvPipeline(pipeline: YuvFramePipeline) {
        pipeline.retire()
        retiredYuvPipelines.add(pipeline)
    }

    /**
     * Closes the retired pipelines. Called once a new session has configured
     * (so nothing targets their surfaces any more), when there is no device
     * to configure one on, and on teardown.
     */
    private fun closeRetiredYuvPipelines() {
        retiredYuvPipelines.forEach { it.close() }
        retiredYuvPipelines.clear()
    }

    /**
     * Rebuilds the session after the YUV pipeline was swapped or dropped.
     * Without a device there is no session to wait for, so the retired
     * pipelines close at once.
     */
    private fun rebuildAfterPipelineChange() {
        if (cameraDevice == null) {
            closeRetiredYuvPipelines()
            return
        }
        rebuildPreviewSession()
    }

    /**
     * Stops [analyzer] and posts its native teardown onto [cameraHandler] —
     * the same handler that runs its frames — so the detector close is
     * strictly ordered after any in-flight [FrameAnalyzer.analyzeYuvFrame]
     * call (see the [FrameAnalyzer.stop]/[FrameAnalyzer.close] contract).
     */
    private fun stopAnalyzer(analyzer: FrameAnalyzer?) {
        if (analyzer == null) return
        analyzer.stop()
        cameraHandler.post { analyzer.close() }
    }

    /** Cancels any armed photo-capture watchdog. */
    private fun cancelPhotoWatchdog() {
        photoWatchdog?.let { cameraHandler.removeCallbacks(it) }
        photoWatchdog = null
    }

    /**
     * Orientation (degrees) for JPEG stills and recording orientation hints,
     * per the Camera2 orientation contract:
     * `(sensorOrientation - displayRotation * sign + 360) % 360`, with
     * sign = +1 for front-facing cameras (mirrored) and -1 for back-facing.
     * Reads the current display rotation so output renders upright for the
     * rotation in effect when the capture starts.
     */
    private fun captureOrientationDegrees(): Int {
        // Camera2/CameraX relative-rotation formula (and the contract
        // documented on onDeviceOrientationChanged):
        //   back:  (sensor - display + 360) % 360
        //   front: (sensor + display) % 360
        // Portrait (display 0/180) is symmetric, so an inverted sign
        // survives casual testing but flips every landscape capture 180°.
        val display = sessionManager.displayRotationDegrees
        val sensor = sensorOrientation().toInt()
        return if (lensDirection() == ApiLensDirection.FRONT) {
            (sensor + display) % 360
        } else {
            (sensor - display + 360) % 360
        }
    }

    /** This camera's [CameraCharacteristics] (camera-service lookup). */
    private fun characteristics(): CameraCharacteristics {
        val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        return cm.getCameraCharacteristics(cameraId)
    }

    /** Lens facing of this camera, mapped to the Pigeon enum. */
    private fun lensDirection(): ApiLensDirection {
        return try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            when (cm.getCameraCharacteristics(cameraId)
                .get(CameraCharacteristics.LENS_FACING)) {
                CameraCharacteristics.LENS_FACING_FRONT -> ApiLensDirection.FRONT
                CameraCharacteristics.LENS_FACING_BACK -> ApiLensDirection.BACK
                else -> ApiLensDirection.EXTERNAL_
            }
        } catch (_: Exception) {
            ApiLensDirection.BACK
        }
    }

    /** Sensor orientation reported for this camera's texture (degrees). */
    private fun sensorOrientation(): Long {
        return try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            (cm.getCameraCharacteristics(cameraId)
                .get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0).toLong()
        } catch (_: Exception) {
            0L
        }
    }

    /**
     * Rebuilds the preview session, optionally including the analysis
     * [ImageReader] surface if frame analysis is currently active.
     *
     * A recording start whose session is still configuring counts as a
     * recording here: a preview session built over it would supersede the
     * recording configuration and the recording would never start.
     */
    private fun rebuildPreviewSession() {
        if ((isRecording || recordingStartPending) && recordingEngine != null) {
            // During recording we rebuild the recording session instead
            val device = cameraDevice ?: return
            createRecordingSession(device)
        } else {
            createPreviewSession()
        }
    }

    /**
     * Drops a recording start that can no longer complete because the
     * camera it was configuring on is gone (device lost, session released)
     * or its start failed: releases the prepared, never-started engine,
     * deletes the empty output file, clears the start flags and tells the
     * session manager no recording is coming. No-op unless a start is
     * pending, and never touches a recording that is already live.
     */
    private fun abandonPendingRecordingStart() {
        if (!recordingStartPending || isRecording) return
        recordingStartPending = false
        recordingStartAborted = false
        isDetectionRecording = false
        cancelRecordingAutoStop()
        recordingEngine?.abandonAndRelease()
        recordingEngine = null
        currentOutputPath?.let { File(it).delete() }
        currentOutputPath = null
        sessionManager.onRecordingEnded()
    }

    private fun createPreviewSession() {
        val device = cameraDevice ?: return

        // Close the old session before creating a new one to prevent
        // the race where the old onConfigured fires on a closed session.
        // The invalidation matters even on the paths that return early
        // below without creating a replacement: a session still
        // configuring on this same device would otherwise still look
        // current and be adopted, targeting a surface we just decided to
        // stop using.
        invalidateInFlightSessions()
        captureSession?.close()
        captureSession = null

        if (previewEnabled && !previewSurfaceValid) {
            // Flutter destroyed the producer's Surface (app backgrounded
            // with Impeller): stay torn down — targeting the abandoned
            // Surface would kill any new session too. The producer's
            // onSurfaceAvailable rebuilds when the app resumes.
            repeatingBuilder = null
            return
        }
        // Analysis-only sessions (roadmap P5.6) never target the preview
        // surface, so the ISP produces the analysis stream alone.
        val previewSurface = if (previewEnabled) surfaceProducer.surface else null

        // Capture the analysis surface reference NOW so that the same
        // surface used to configure the session is the one added to the
        // CaptureRequest inside onConfigured. Without this snapshot, a
        // concurrent startFrameAnalysis/stopFrameAnalysis could swap the
        // yuvPipeline between session creation and onConfigured,
        // leading to "CaptureRequest contains unconfigured Surface".
        val analysisSurface = yuvPipeline?.surface

        val surfaces = mutableListOf<Surface>()
        previewSurface?.let { surfaces.add(it) }
        analysisSurface?.let { surfaces.add(it) }
        // Include the JPEG target as a session output (it is only fed by the
        // one-shot still request, never the repeating preview request).
        photoReader?.surface?.let { surfaces.add(it) }

        if (surfaces.isEmpty()) {
            // Preview disabled and nothing else consuming yet: there is no
            // session to configure. startFrameAnalysis rebuilds once the
            // analysis reader exists.
            repeatingBuilder = null
            return
        }
        // A repeating request needs a target that actually streams; the
        // JPEG reader is only fed by one-shot still captures.
        val repeatingTargets = listOfNotNull(previewSurface, analysisSurface)
        if (repeatingTargets.isEmpty()) {
            repeatingBuilder = null
            return
        }

        val generation = ++sessionGeneration
        device.createCaptureSession(
            surfaces,
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    if (isStaleConfiguration(generation, device)) {
                        session.close()
                        return
                    }
                    captureSession = session
                    closeRetiredYuvPipelines()
                    try {
                        val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                        repeatingTargets.forEach(builder::addTarget)
                        // Central control-state application: torch/zoom/
                        // regions (and the AF mode) survive every rebuild.
                        controlState.applyTo(builder)
                        repeatingBuilder = builder
                        session.setRepeatingRequest(
                            builder.build(), repeatingCaptureCallback, cameraHandler,
                        )
                        sessionManager.sendStateChanged("previewing")
                    } catch (e: Exception) {
                        // Past the staleness guard this is a real failure,
                        // not a teardown that raced us.
                        sessionManager.sendError("session_error", "Session closed: ${e.message}", cameraId)
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    // A session belonging to a camera we have already torn
                    // down failing to configure is expected and irrelevant;
                    // reporting it would blame the CURRENT camera, and
                    // failing the pending switch would fail the NEW one.
                    if (isStaleConfiguration(generation, device)) {
                        session.close()
                        return
                    }
                    failPendingSwitch(
                        "session_error", "Failed to configure preview session",
                    )
                    sessionManager.sendError("session_error", "Failed to configure preview session", cameraId)
                }
            },
            cameraHandler,
        )
    }

    /**
     * Whether a session-configuration callback belongs to a configuration
     * that has since been superseded or torn down.
     *
     * True when another session was created after this one, or when the
     * device it was configured on is no longer the open device — the switch
     * case, where [switchCamera] closed the camera while the HAL was still
     * configuring.
     */
    private fun isStaleConfiguration(
        generation: Int,
        device: CameraDevice,
    ): Boolean = generation != sessionGeneration || cameraDevice !== device

    /**
     * Builds and prepares the [MediaRecorder]. [videoBitrate] (bits/second)
     * overrides the default video encoding bitrate; values below a sane
     * minimum are coerced up so the encoder never chokes. [recordAudio]
     * false skips the audio source AND encoder entirely (video-only file,
     * no microphone access).
     */
    @SuppressLint("MissingPermission")
    private fun setupMediaRecorder(
        outputFile: File,
        videoBitrate: Long?,
        recordAudio: Boolean,
        videoCodec: String? = null,
        timelapseSpeed: Double? = null,
    ): MediaRecorderEngine {
        val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(context)
        } else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }

        recorder.apply {
            if (recordAudio) setAudioSource(MediaRecorder.AudioSource.MIC)
            setVideoSource(MediaRecorder.VideoSource.SURFACE)
            setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            setOutputFile(outputFile.absolutePath)
            setVideoEncodingBitRate(
                videoBitrate
                    ?.coerceIn(MIN_VIDEO_BITRATE, Int.MAX_VALUE.toLong())
                    ?.toInt()
                    ?: DEFAULT_VIDEO_BITRATE,
            )
            // Encode at the rate the sensor is actually delivering (F3.2):
            // declaring 30 while a 60 fps session feeds the surface makes
            // the muxed track claim half its real rate, so players show a
            // 2x-slow clip.
            setVideoFrameRate(recordingFps.toInt())
            // Timelapse (F3.2): capture at fps/speed, play at fps —
            // MediaRecorder's native timelapse path (audio-free by
            // contract; the caller already dropped the audio source).
            timelapseSpeed?.let { setCaptureRate(recordingFps / it) }
            setVideoSize(resolution.width, resolution.height)
            setVideoEncoder(videoEncoderFor(videoCodec))
            if (recordAudio) {
                setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                setAudioEncodingBitRate(128_000)
                setAudioSamplingRate(44_100)
            }
            // Computed at start time so the rotation in effect now — not at
            // session build time — orients the recording.
            setOrientationHint(captureOrientationDegrees())
            setOnErrorListener { _, what, extra ->
                sessionManager.sendError(
                    "recording_error",
                    "MediaRecorder error (what=$what, extra=$extra)",
                    cameraId,
                )
            }
            setOnInfoListener { _, what, extra ->
                when (what) {
                    MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED,
                    MediaRecorder.MEDIA_RECORDER_INFO_MAX_FILESIZE_REACHED ->
                        // The recorder already stopped writing; finish through
                        // the normal stop path so VideoFileReady still fires.
                        stopRecording()
                    else -> sessionManager.sendError(
                        "recording_info",
                        "MediaRecorder info (what=$what, extra=$extra)",
                        cameraId,
                    )
                }
            }
            prepare()
        }
        return MediaRecorderEngine(recorder)
    }

    private fun createRecordingSession(device: CameraDevice) {
        // Null while the producer's Surface is destroyed (app backgrounded
        // with Impeller): the recording session then runs without a preview
        // target and the recorder keeps encoding.
        val previewSurface =
            if (previewSurfaceValid) surfaceProducer.surface else null
        val recorderSurface = recordingEngine!!.surface

        captureSession?.close()
        captureSession = null

        // Snapshot the analysis surface to guarantee the same reference
        // is used for both session configuration and CaptureRequest targets.
        val analysisSurface = yuvPipeline?.surface

        val surfaces = mutableListOf(recorderSurface)
        previewSurface?.let { surfaces.add(0, it) }
        analysisSurface?.let { surfaces.add(it) }
        photoReader?.surface?.let { surfaces.add(it) }

        val generation = ++sessionGeneration
        device.createCaptureSession(
            surfaces,
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    if (isStaleConfiguration(generation, device)) {
                        // Superseded by a newer configuration of the same
                        // device (a rebuild): only this session is stale,
                        // the engine and the file belong to the newer one.
                        // Only when the device itself went away (release,
                        // or a device error) is a prepared, never-started
                        // recorder dropped with its empty file, rather than
                        // leaving an unstoppable pending start.
                        session.close()
                        if (cameraDevice !== device) abandonPendingRecordingStart()
                        return
                    }
                    if (recordingStartAborted) {
                        // stopRecording arrived while this session was
                        // configuring: never start the recorder. Tear the
                        // prepared recorder down, drop the (empty) output
                        // file, and restore the preview.
                        recordingStartPending = false
                        recordingStartAborted = false
                        cancelRecordingAutoStop()
                        recordingEngine?.abandonAndRelease()
                        recordingEngine = null
                        currentOutputPath?.let { File(it).delete() }
                        currentOutputPath = null
                        sessionManager.onRecordingEnded()
                        createPreviewSession()
                        return
                    }
                    captureSession = session
                    closeRetiredYuvPipelines()
                    try {
                        val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD)
                        previewSurface?.let { builder.addTarget(it) }
                        builder.addTarget(recorderSurface)
                        analysisSurface?.let { builder.addTarget(it) }
                        // Central control-state application: torch/zoom/
                        // regions (and the AF mode) survive every rebuild.
                        controlState.applyTo(builder)
                        repeatingBuilder = builder
                        session.setRepeatingRequest(
                            builder.build(), repeatingCaptureCallback, cameraHandler,
                        )
                        if (!isRecording) {
                            // Fresh start. On a mid-recording session
                            // rebuild (startFrameAnalysis while recording)
                            // the recorder is already live and start()
                            // would throw IllegalStateException.
                            recordingEngine?.start()
                            isRecording = true
                            recordingStartPending = false
                            sessionManager.sendStateChanged("recording")
                        }
                    } catch (e: Exception) {
                        sessionManager.sendError("session_error", "Session closed: ${e.message}", cameraId)
                        if (recordingStartPending && !isRecording) {
                            abandonPendingRecordingStart()
                            try {
                                createPreviewSession()
                            } catch (restoreError: Exception) {
                                sessionManager.sendError(
                                    "session_error",
                                    "Failed to restore preview: ${restoreError.message}",
                                    cameraId,
                                )
                            }
                        }
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    if (isStaleConfiguration(generation, device)) {
                        // Same reasoning as the preview path: this belongs
                        // to a superseded configuration or to a camera
                        // already torn down. Rebuilding a preview here
                        // would target the wrong session or device, and
                        // the recorder is only dropped when the device
                        // itself is gone.
                        session.close()
                        if (cameraDevice !== device) abandonPendingRecordingStart()
                        return
                    }
                    // Fresh start: the prepared recorder never started.
                    // Mid-recording rebuild: the live recording is dead with
                    // the session — either way release the recorder, clear
                    // the recording state, and rebuild the preview so the
                    // app is not left with a dead preview.
                    recordingStartPending = false
                    recordingStartAborted = false
                    isRecording = false
                    isPaused = false
                    cancelRecordingAutoStop()
                    recordingEngine?.abandonAndRelease()
                    recordingEngine = null
                    currentOutputPath = null
                    sessionManager.sendError("session_error", "Failed to configure recording session", cameraId)
                    sessionManager.onRecordingEnded()
                    createPreviewSession()
                }
            },
            cameraHandler,
        )
    }

    /**
     * Creates the persistent JPEG [ImageReader] used for still capture and
     * wires its listener once. The listener writes the file and resolves the
     * pending [takePicture] callback, all on [cameraHandler].
     */
    private fun setupPhotoReader() {
        if (photoReader != null) return
        val size = photoJpegSize()
        val reader = ImageReader.newInstance(
            size.width, size.height, ImageFormat.JPEG, 2,
        )
        reader.setOnImageAvailableListener({ r ->
            val image = r.acquireLatestImage() ?: return@setOnImageAvailableListener
            // Capture identity: only the image whose sensor timestamp
            // matches the pending capture's onCaptureStarted timestamp may
            // resolve it. A late JPEG from an earlier (timed-out) capture
            // is dropped and the watchdog stays armed. A JPEG that beats
            // its own onCaptureStarted is held until that callback can
            // check it (see earlyPhotoImage).
            if (pendingPhoto == null) {
                image.close()
                return@setOnImageAvailableListener
            }
            val expected = pendingPhotoTimestamp
            if (expected == null) {
                dropEarlyPhoto()
                earlyPhotoImage = image
                return@setOnImageAvailableListener
            }
            if (image.timestamp != expected) {
                image.close()
                return@setOnImageAvailableListener
            }
            deliverPhoto(image)
        }, cameraHandler)
        photoReader = reader
    }

    /**
     * JPEG size for the persistent photo reader, chosen by hardware level.
     *
     * The photo reader is attached to BOTH the preview session
     * (PRIV + YUV + JPEG) and the recording session (PRIV + PRIV + YUV +
     * JPEG). FULL/LEVEL_3 devices guarantee those combinations with a
     * maximum-size JPEG, so they keep full sensor resolution. The
     * LIMITED/EXTERNAL guaranteed stream tables do NOT include
     * PRIV+PRIV+YUV+JPEG(max) — configuring it can fail outright — so there
     * the reader is capped to the largest JPEG size whose area is at most
     * [LIMITED_JPEG_AREA_FACTOR]x the preview area. Trade-off: stills on
     * LIMITED devices lose sensor-native resolution in exchange for a
     * session configuration the device must support; if no JPEG size fits
     * the budget, the smallest available one is used.
     */
    private fun photoJpegSize(): Size {
        return try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val characteristics = cm.getCameraCharacteristics(cameraId)
            val sizes = characteristics
                .get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                ?.getOutputSizes(ImageFormat.JPEG)
                ?.toList()
                .orEmpty()
            if (sizes.isEmpty()) return resolution

            val level = characteristics.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)
            if (level == CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_FULL ||
                level == CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_3
            ) {
                return sizes.maxByOrNull { it.width.toLong() * it.height } ?: resolution
            }

            val budget =
                LIMITED_JPEG_AREA_FACTOR * resolution.width.toLong() * resolution.height
            sizes.filter { it.width.toLong() * it.height <= budget }
                .maxByOrNull { it.width.toLong() * it.height }
                ?: sizes.minByOrNull { it.width.toLong() * it.height }
                ?: resolution
        } catch (_: Exception) {
            resolution
        }
    }

    companion object {
        /** Smooth-zoom step cadence (F1.2), ~30 request updates/sec. */
        private const val ZOOM_RAMP_STEP_MS = 33L

        /** Default video encoding bitrate when none is configured (bits/sec). */
        private const val DEFAULT_VIDEO_BITRATE = 10_000_000

        /** Floor for configured video bitrates (bits/sec). */
        private const val MIN_VIDEO_BITRATE = 100_000L

        /** How long a still capture may stay pending before the watchdog fails it. */
        private const val PHOTO_CAPTURE_TIMEOUT_MS = 5_000L

        /**
         * How long a camera switch may wait for the new camera's first
         * frame before its Dart future is failed.
         */
        private const val SWITCH_TIMEOUT_MS = 4_000L

        /**
         * How long a released session keeps its camera thread alive for an
         * open that has not reported back yet, so the device can still be
         * closed when it arrives.
         */
        private const val OPEN_SETTLE_TIMEOUT_MS = 5_000L

        // Encoder frame rate when the session was initialized without an
        // explicit fps (F3.2).
        private const val DEFAULT_RECORDING_FPS = 30

        /**
         * On LIMITED/EXTERNAL hardware the photo reader is capped to this
         * multiple of the preview area (see [photoJpegSize]).
         */
        private const val LIMITED_JPEG_AREA_FACTOR = 2L
    }
}
