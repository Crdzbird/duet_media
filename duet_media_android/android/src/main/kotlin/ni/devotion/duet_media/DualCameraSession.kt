package ni.devotion.duet_media

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.ImageFormat
import android.hardware.camera2.*
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.SessionConfiguration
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
import androidx.annotation.RequiresApi
import io.flutter.view.TextureRegistry
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.*

/**
 * Camera2-based dual-camera session using concurrent camera support (API 30+).
 *
 * Opens both a front and back camera simultaneously, each rendering to its own
 * [TextureRegistry.SurfaceProducer] and recording via its own [MediaRecorder].
 *
 * Events are sent to Dart via [CameraSessionManager]'s helper methods which
 * use the Pigeon-generated [DuetMediaFlutterApi].
 *
 * Threading: the primary camera thread owns ALL shared session state —
 * devices, sessions, recorders, photo slot, detection actions, timers.
 * Public [CameraSession] methods are thin wrappers that hop onto it via
 * [runOnPrimaryThread], and every callback that mutates shared state
 * (Camera2 device/session callbacks for BOTH cameras, photo capture
 * callbacks, recorder listeners, timers) is delivered on [primaryHandler].
 * The secondary camera thread services only that camera's YUV reader
 * listener, which touches nothing but the per-stream analyzer/streamer
 * objects (single-threaded by construction) read through the two fields
 * that stay @Volatile. [release] is the one exception — see its doc.
 */
@RequiresApi(Build.VERSION_CODES.R)
class DualCameraSession(
    private val context: Context,
    private val primaryCameraId: String,
    private val secondaryCameraId: String,
    private val primarySurfaceProducer: TextureRegistry.SurfaceProducer,
    private val secondarySurfaceProducer: TextureRegistry.SurfaceProducer,
    private val primaryResolution: Size,
    private val secondaryResolution: Size,
    private val sessionManager: CameraSessionManager,
    private val primaryTargetFps: Int? = null,
    private val primaryStabilization: String? = null,
    private val secondaryTargetFps: Int? = null,
    private val secondaryStabilization: String? = null,
) : CameraSession {

    // Confined to the primary camera thread: every public mutator hops there
    // via [runOnPrimaryThread], and both cameras' device/session callbacks
    // are delivered on primaryHandler — so no @Volatile and no
    // check-then-act races.
    private var primaryDevice: CameraDevice? = null
    private var secondaryDevice: CameraDevice? = null
    private var primarySession: CameraCaptureSession? = null
    private var secondarySession: CameraCaptureSession? = null
    private var primaryRecorder: MediaRecorder? = null
    private var secondaryRecorder: MediaRecorder? = null

    private val primaryThread = HandlerThread("DualCam-Primary").apply { start() }
    private val secondaryThread = HandlerThread("DualCam-Secondary").apply { start() }
    private val primaryHandler = Handler(primaryThread.looper)
    private val secondaryHandler = Handler(secondaryThread.looper)

    // Effective per-camera preview/record resolutions. Start at the
    // constructor values (already clamped by CameraSessionManager to the
    // capability checker's dual limit) and may be stepped further down when
    // [CameraDevice.isSessionConfigurationSupported] rejects a planned
    // configuration (see [validateSessionConfiguration]).
    // Primary-thread-confined.
    private var effectivePrimaryResolution: Size = primaryResolution
    private var effectiveSecondaryResolution: Size = secondaryResolution

    // Primary-thread-confined recording state.
    private var isRecording = false
    private var isPaused = false
    private var primaryOutputPath: String? = null
    private var secondaryOutputPath: String? = null

    // Recorder start gating: each camera's recording session marks itself
    // ready in onConfigured, and the recorders only start once BOTH are ready
    // — so a failed (or never-arriving) secondary configuration can never
    // leave one recorder running alone. Reset at every recording start, in
    // the failure cleanup, and on stop. Primary-thread-confined (both
    // cameras' session callbacks are delivered on primaryHandler).
    // Composited recording (F3.1): when non-null the recording is ONE
    // file via the GL composer + MediaCodec pipeline; the two per-camera
    // recorders stay null. Primary-thread confined.
    private var compositePipeline: CompositeRecordingPipeline? = null
    private var compositeOutputPath: String? = null
    // The pipeline surface each camera feeds (mapping depends on
    // frontIsMain); mid-recording session rebuilds must re-target these,
    // not the null per-camera recorders.
    private var compositePrimarySurface: Surface? = null
    private var compositeSecondarySurface: Surface? = null

    private var primaryRecordingSessionReady = false
    private var secondaryRecordingSessionReady = false

    /**
     * Per-camera capture-session generations, bumped every time a session
     * is (re)built for that camera and when its in-flight configurations
     * are invalidated.
     *
     * createCaptureSession is asynchronous: its onConfigured or
     * onConfigureFailed lands on primaryHandler after whatever was queued
     * in the meantime, which can be a newer configuration of the same
     * camera or the teardown of its device. A callback whose generation is
     * no longer current only closes its own session; see
     * [isStaleConfiguration]. Primary-thread confined.
     */
    private var primarySessionGeneration = 0
    private var secondarySessionGeneration = 0

    /** Starts a new capture-session generation for one camera. */
    private fun nextSessionGeneration(isPrimary: Boolean): Int =
        if (isPrimary) ++primarySessionGeneration else ++secondarySessionGeneration

    /**
     * Whether a session-configuration callback belongs to a configuration
     * that has since been superseded (a newer session was built for that
     * camera) or whose device is no longer the open device.
     */
    private fun isStaleConfiguration(
        generation: Int,
        device: CameraDevice,
        isPrimary: Boolean,
    ): Boolean =
        if (isPrimary) {
            generation != primarySessionGeneration || primaryDevice !== device
        } else {
            generation != secondarySessionGeneration || secondaryDevice !== device
        }

    /**
     * Identifies the pair of camera opens this session currently wants.
     * Bumped for every dual open and by everything that makes an in-flight
     * open unwanted (see [invalidateInFlightOpen]), so the open callbacks
     * can tell whether the device they were handed is still one to bind.
     * A stale onOpened closes its device. Primary-thread confined.
     */
    private var openGeneration = 0

    /**
     * True from the dual open until both cameras have settled (or the open
     * timed out), while that open is still the wanted one. A second
     * startPreview in that window must not open the cameras again.
     * Primary-thread confined.
     */
    private var openInFlight = false

    /**
     * Opens, of any generation, whose first callback has not arrived yet.
     * [release] keeps the camera threads alive until they have settled (or
     * a timeout passes): a device delivered to a dead looper is never
     * handed to anyone and therefore never closed. Primary-thread confined.
     */
    private var unsettledOpens = 0

    /**
     * Set by [release]. A released session opens nothing and adopts
     * nothing. Primary-thread confined.
     */
    private var released = false

    /**
     * Makes a dual open still in flight unwanted. Its later callbacks
     * close the devices they are handed, and a camera that already opened
     * while the other was still pending is closed here: no capture session
     * exists before both have settled, so nothing else references it.
     * Called by release and stopPreview.
     */
    private fun invalidateInFlightOpen() {
        openGeneration++
        if (!openInFlight) return
        openInFlight = false
        primaryDevice?.close()
        primaryDevice = null
        secondaryDevice?.close()
        secondaryDevice = null
    }

    /**
     * One open reached its first callback. Lets a released session's
     * threads quit once the last outstanding open has been closed, behind
     * the same short delay [release] uses for close callbacks.
     */
    private fun openCallbackSettled() {
        unsettledOpens--
        if (released && unsettledOpens == 0) {
            primaryHandler.postDelayed({ primaryThread.quitSafely() }, 300L)
            secondaryHandler.postDelayed({ secondaryThread.quitSafely() }, 300L)
        }
    }

    // Auto-capture
    private var autoCaptureRunnable: Runnable? = null
    private var autoCaptureHandler: Handler? = null
    private var autoCaptureFrameCount = 0
    private var autoCaptureFrameInterval = 0

    // Whether each SurfaceProducer currently has a valid Surface. Flipped
    // by the producer lifecycle callbacks; while false, that camera's
    // session (re)builds omit the preview target — with Impeller the
    // Surface is destroyed on app background, and targeting an abandoned
    // Surface kills the whole capture session. Primary-thread-confined.
    private var primaryPreviewSurfaceValid = true
    private var secondaryPreviewSurfaceValid = true

    /**
     * Attached to the PRIMARY camera's repeating requests so FRAME_INTERVAL
     * auto-capture counts real frames (matching iOS, which counts on the
     * back camera). Zero per-frame work while the mode is inactive
     * (interval 0). Runs on [primaryHandler] — the confinement thread — so
     * it may touch session state and call [capturePhoto] directly. While a
     * photo is pending the counter HOLDS at the threshold instead of
     * resetting, so the capture fires on the first free frame rather than
     * spamming "already in progress" failures.
     */
    private val primaryRepeatingCaptureCallback =
        object : CameraCaptureSession.CaptureCallback() {
            override fun onCaptureCompleted(
                session: CameraCaptureSession,
                request: CaptureRequest,
                result: TotalCaptureResult,
            ) {
                val interval = autoCaptureFrameInterval
                if (interval <= 0) return
                if (autoCaptureFrameCount < interval) autoCaptureFrameCount++
                if (autoCaptureFrameCount >= interval && pendingPhoto == null) {
                    autoCaptureFrameCount = 0
                    capturePhoto(primaryCameraId, null) { captureResult ->
                        captureResult.exceptionOrNull()?.let {
                            sessionManager.sendError(
                                "auto_capture_error",
                                it.message ?: "Unknown error",
                                primaryCameraId,
                            )
                        }
                    }
                }
            }
        }

    // Frame analysis. Each camera's YUV reader is shared with frame
    // streaming: either consumer keeps it alive, and the listener gates each
    // one independently per frame. The fields are written only on the primary
    // thread; the primary reader/analyzer/streamer fields are also read there
    // (the primary YUV listener runs on primaryHandler), so they need no
    // @Volatile. The secondary analyzer/streamer fields KEEP @Volatile: the
    // secondary YUV reader listener reads them on the secondary camera
    // thread while the primary thread (owner) writes them.
    private var analysisReader: ImageReader? = null
    private var frameAnalyzer: FrameAnalyzer? = null

    // Eco power profile (roadmap P5.2): biases the thermal ladder one
    // rung earlier so cadence is shed while the device is warming
    // rather than after it is hot. Set from the analysis config.
    private var thermalEcoBias = false

    private var secondaryAnalysisReader: ImageReader? = null
    @Volatile // written on the primary thread, read by the secondary YUV listener
    private var secondaryFrameAnalyzer: FrameAnalyzer? = null

    // Frame streaming state, one streamer per camera so a detection streams
    // the camera that saw it (both run concurrently with `both` analyzing).
    // Each consumes its camera's shared analysis reader, never a second
    // ImageReader on that camera. Manual startStreaming picks per
    // ApiStreamConfig.camera: back = primary, front = secondary, both = both.
    private var frameStreamer: FrameStreamer? = null
    @Volatile // written on the primary thread, read by the secondary YUV listener
    private var secondaryFrameStreamer: FrameStreamer? = null

    // Session-level interval gate for auto-photos: with `both` cameras
    // analyzing, each FrameAnalyzer debounces independently, so without this
    // a single event could capture one photo per camera back-to-back. The
    // interval is photoIntervalMs when configured, else the event debounce.
    // Primary-thread-confined (detection events hop there).
    private var lastAutoPhotoMs = 0L
    private var autoPhotoIntervalMs = 3000L

    // Detection-action state. Written by startFrameAnalysis/stopFrameAnalysis
    // and read by detection events — all on the primary thread.
    // Its photoJpegQuality applies only to detection-triggered auto-photos;
    // manual takePicture passes its own quality (null = platform default).
    private var detectionActions: ApiDetectionActionConfig? = null

    // Per-class action overrides (F2.4): winning class id -> its action
    // set; classes without an entry use [detectionActions]. Lifecycle
    // mirrors [detectionActions] exactly.
    private var detectionClassActions: Map<Long, ApiDetectionActionConfig> =
        emptyMap()
    private var detectionStreamConfig: ApiStreamConfig? = null

    // True while a (dual) recording started BY DETECTION is in flight. Set
    // before the async session rebuilds land so back-to-back events cannot
    // double-start, and cleared by stopRecording. Manual recordings never set
    // it and are therefore never auto-stopped. Primary-thread-confined.
    private var isDetectionRecording = false

    // Auto-stop timer slot shared by detection-triggered recordings (sliding
    // window + hard cap) and manual recordings with maxDurationMs. Lives on
    // primaryHandler (recording is session-wide); only one recording — manual
    // OR detection — exists at a time, so the single slot is never contended.
    // Detection events from either camera reschedule it (both hop to the
    // primary thread first) and stopRecording cancels it.
    private val recordingAutoStopRunnable = Runnable { stopRecording() }

    // Start time (elapsedRealtime) of the current detection-triggered
    // recording; anchors the maxRecordingDurationMs hard cap so window
    // extensions can never push the auto-stop past start + cap. Shifted
    // forward by the paused duration on resume so the cap measures recorded
    // time, not wall time.
    private var detectionRecordingStartMs = 0L

    // Pause-aware auto-stop bookkeeping (all primary-thread-confined):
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

    // Persistent per-camera JPEG capture targets on the live multicam session
    // (sized to the per-camera preview resolution to stay within the
    // concurrent-camera stream budget). One in-flight capture at a time.
    // Primary-thread-confined: both readers' listeners and both cameras'
    // capture callbacks are delivered on primaryHandler because they resolve
    // the shared pendingPhoto slot.
    private var primaryPhotoReader: ImageReader? = null
    private var secondaryPhotoReader: ImageReader? = null
    private var pendingPhoto: ((Result<String>) -> Unit)? = null
    private var pendingPhotoPath: String? = null

    // Identity of the pending capture: which camera it targets and (once
    // onCaptureStarted fires) its sensor timestamp. Both photo readers
    // share the single pending slot, so without these a late JPEG from the
    // other camera — or from an earlier timed-out capture — could resolve
    // the current capture with the wrong image.
    private var pendingPhotoCameraId: String? = null
    private var pendingPhotoTimestamp: Long? = null

    /**
     * A JPEG from the targeted camera that arrived before its capture's
     * onCaptureStarted. Both are posted to primaryHandler from different
     * camera-service threads, so the image can be dispatched first.
     * Dropping it left the capture to time out, so it is held here until
     * onCaptureStarted supplies the timestamp to match it against (see
     * [resolveEarlyPhoto]). Primary-thread confined.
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
        val camId = pendingPhotoCameraId
        earlyPhotoImage = null
        if (camId != null && early.timestamp == timestamp) {
            deliverPhoto(early, camId)
        } else {
            early.close()
        }
    }

    /**
     * Resolves the pending capture with [image] from camera [camId]:
     * writes the JPEG, emits photoCaptured, completes the caller and
     * closes the image.
     */
    private fun deliverPhoto(image: Image, camId: String) {
        cancelPhotoWatchdog()
        val callback = pendingPhoto
        val path = pendingPhotoPath
        pendingPhoto = null
        pendingPhotoPath = null
        pendingPhotoCameraId = null
        pendingPhotoTimestamp = null
        try {
            if (callback != null && path != null) {
                val buffer = image.planes[0].buffer
                val bytes = ByteArray(buffer.remaining())
                buffer.get(bytes)
                FileOutputStream(File(path)).use { it.write(bytes) }
                sessionManager.sendPhotoCaptured(path, camId)
                callback(Result.success(path))
            }
        } catch (e: Exception) {
            callback?.invoke(Result.failure(e))
        } finally {
            image.close()
        }
    }

    // Recording start is asynchronous (two capture-session configurations):
    // these cover the window between startRecording and maybeStartRecorders
    // so a second start is rejected instead of leaking live recorders, and
    // a stop that lands mid-configuration aborts the start instead of being
    // swallowed by the !isRecording early-return.
    private var recordingStartPending = false
    private var recordingStartAborted = false

    // Watchdog armed alongside each pendingPhoto (always on primaryHandler,
    // which owns the photo slot): if neither the JPEG listener nor
    // onCaptureFailed resolves the capture in time, it fails and clears the
    // pending state so later captures are not rejected forever. Cancelled on
    // every normal resolution path; the identity check inside the runnable
    // makes a missed cancellation harmless.
    private var photoWatchdog: Runnable? = null

    // Per-camera capture-control state (torch/zoom/metering regions),
    // primary-thread-confined like all shared session state. Composed into
    // EVERY repeating request via controlState.applyTo() — the single
    // application point — so the controls survive preview/recording/
    // analysis-surface rebuilds on either camera. Lazy because the
    // characteristics lookups belong on the primary thread.
    private val primaryControlState by lazy {
        CameraControlState(characteristics(primaryCameraId)).also {
            primaryTargetFps?.let(it::setTargetFps)
            it.stabilization = primaryStabilization
        }
    }
    private val secondaryControlState by lazy {
        CameraControlState(characteristics(secondaryCameraId)).also {
            secondaryTargetFps?.let(it::setTargetFps)
            it.stabilization = secondaryStabilization
        }
    }

    // The builders behind each camera's CURRENT repeating request (preview
    // or record), stored in onConfigured so live control changes can
    // re-apply the control state without a session rebuild. Primary-thread-
    // confined (both cameras' session callbacks land on primaryHandler);
    // stale builders are harmless because refreshRepeatingRequest() checks
    // the session field first.
    private var primaryRepeatingBuilder: CaptureRequest.Builder? = null
    private var secondaryRepeatingBuilder: CaptureRequest.Builder? = null

    // -------------------------------------------------------------------------
    // CameraSession interface
    // -------------------------------------------------------------------------

    override fun startPreview() {
        runOnPrimaryThread { startPreviewOnPrimaryThread() }
    }

    @SuppressLint("MissingPermission")
    private fun startPreviewOnPrimaryThread() {
        if (released) return
        if (openInFlight) return
        // Idempotent: avoid reopening already-open devices (leak / max-in-use).
        // After stopPreview() the devices stay open but the capture sessions
        // are gone — re-arm them (each rebuild re-attaches that camera's
        // analysis/streaming surface) instead of silently doing nothing.
        if (primaryDevice != null || secondaryDevice != null) {
            if (primarySession == null) {
                primaryDevice?.let { rebuildPrimaryPreviewSession(it) }
            }
            if (secondarySession == null) {
                secondaryDevice?.let { rebuildSecondaryPreviewSession(it) }
            }
            return
        }
        val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager

        // Verify concurrent camera support
        val concurrentSets = cameraManager.concurrentCameraIds
        val supportedPair = concurrentSets.any { set ->
            set.contains(primaryCameraId) && set.contains(secondaryCameraId)
        }
        if (!supportedPair) {
            sessionManager.sendError(
                "dual_camera_unsupported",
                "Cameras $primaryCameraId and $secondaryCameraId cannot run concurrently",
            )
            return
        }

        // Both open callbacks are delivered on primaryHandler — the owner of
        // all shared session state — so a plain counter replaces the old
        // CountDownLatch (awaiting it here would deadlock now that this
        // method itself runs on primaryHandler). The delayed runnable
        // preserves the old 5-second await; opens landing after the timeout
        // are closed immediately so they never block the camera.
        var pendingOpens = 2
        var timedOut = false
        val generation = ++openGeneration
        openInFlight = true
        var primaryOpenSettled = false
        var secondaryOpenSettled = false

        fun settlePrimaryOpen() {
            if (primaryOpenSettled) return
            primaryOpenSettled = true
            openCallbackSettled()
        }

        fun settleSecondaryOpen() {
            if (secondaryOpenSettled) return
            secondaryOpenSettled = true
            openCallbackSettled()
        }

        // Closes whichever device opened during a failed settle and nulls
        // its field — a half-open dual session would otherwise hold the
        // camera hostage from other apps until release().
        fun closePartiallyOpenedDevices() {
            primaryDevice?.close()
            primaryDevice = null
            secondaryDevice?.close()
            secondaryDevice = null
        }

        fun openSettled() {
            if (pendingOpens == 0) return // late disconnect/error after open
            pendingOpens--
            if (pendingOpens > 0 || timedOut) return
            openInFlight = false
            if (primaryDevice != null && secondaryDevice != null) {
                setupPhotoReaders()
                createPreviewSession(primaryDevice!!, true)
                createPreviewSession(secondaryDevice!!, false)
            } else {
                openGeneration++
                closePartiallyOpenedDevices()
                sessionManager.sendError("dual_camera_error", "Failed to open both cameras")
            }
        }

        primaryHandler.postDelayed({
            if (generation == openGeneration && pendingOpens > 0) {
                timedOut = true
                openInFlight = false
                closePartiallyOpenedDevices()
                sessionManager.sendError("dual_camera_error", "Failed to open both cameras")
            }
        }, OPEN_TIMEOUT_MS)

        unsettledOpens++
        try {
            cameraManager.openCamera(primaryCameraId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    settlePrimaryOpen()
                    if (timedOut || generation != openGeneration) {
                        // The settle window already expired and failure was
                        // reported, or this open is no longer wanted: a late
                        // open must not linger half-alive.
                        camera.close()
                        return
                    }
                    primaryDevice = camera
                    openSettled()
                }
                override fun onDisconnected(camera: CameraDevice) {
                    settlePrimaryOpen()
                    if (generation != openGeneration && camera !== primaryDevice) {
                        camera.close()
                        return
                    }
                    if (pendingOpens > 0) {
                        camera.close()
                        primaryDevice = null
                        sessionManager.sendError("camera_disconnected", "Primary camera disconnected", primaryCameraId)
                        openSettled()
                    } else {
                        handleDualDeviceLost(camera, "camera_disconnected", "Primary camera disconnected", primaryCameraId)
                    }
                }
                override fun onError(camera: CameraDevice, error: Int) {
                    settlePrimaryOpen()
                    if (generation != openGeneration && camera !== primaryDevice) {
                        camera.close()
                        return
                    }
                    if (pendingOpens > 0) {
                        camera.close()
                        primaryDevice = null
                        sessionManager.sendError("camera_error", "Primary camera error: $error", primaryCameraId)
                        openSettled()
                    } else {
                        handleDualDeviceLost(camera, "camera_error", "Primary camera error: $error", primaryCameraId)
                    }
                }
            }, primaryHandler)
        } catch (e: Exception) {
            settlePrimaryOpen()
            throw e
        }

        // Delivered on primaryHandler too: secondaryDevice is primary-owned
        // shared state (the secondary thread only services that camera's YUV
        // reader listener).
        unsettledOpens++
        try {
            cameraManager.openCamera(secondaryCameraId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    settleSecondaryOpen()
                    if (timedOut || generation != openGeneration) {
                        // See the primary onOpened: never keep a post-timeout
                        // or unwanted open.
                        camera.close()
                        return
                    }
                    secondaryDevice = camera
                    openSettled()
                }
                override fun onDisconnected(camera: CameraDevice) {
                    settleSecondaryOpen()
                    if (generation != openGeneration && camera !== secondaryDevice) {
                        camera.close()
                        return
                    }
                    if (pendingOpens > 0) {
                        camera.close()
                        secondaryDevice = null
                        sessionManager.sendError("camera_disconnected", "Secondary camera disconnected", secondaryCameraId)
                        openSettled()
                    } else {
                        handleDualDeviceLost(camera, "camera_disconnected", "Secondary camera disconnected", secondaryCameraId)
                    }
                }
                override fun onError(camera: CameraDevice, error: Int) {
                    settleSecondaryOpen()
                    if (generation != openGeneration && camera !== secondaryDevice) {
                        camera.close()
                        return
                    }
                    if (pendingOpens > 0) {
                        camera.close()
                        secondaryDevice = null
                        sessionManager.sendError("camera_error", "Secondary camera error: $error", secondaryCameraId)
                        openSettled()
                    } else {
                        handleDualDeviceLost(camera, "camera_error", "Secondary camera error: $error", secondaryCameraId)
                    }
                }
            }, primaryHandler)
        } catch (e: Exception) {
            settleSecondaryOpen()
            throw e
        }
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
        runOnPrimaryThread {
            if (engine == "mediaCodec" && composite == null) {
                // The spike engine is single-camera only; record anyway on
                // the production engine rather than failing the command.
                sessionManager.sendCaptureEvent(
                    ApiCaptureEvent(
                        type = "info",
                        message = "mediaCodec engine is single-camera-only " +
                            "(spike): dual recording uses MediaRecorder",
                    ),
                )
            }
            startRecordingOnPrimaryThread(
                outputDirectory, videoBitrate, maxDurationMs, audioEnabled,
                videoCodec, timelapseSpeed, composite,
            )
        }
    }

    private fun startRecordingOnPrimaryThread(
        outputDirectory: String?,
        videoBitrate: Long?,
        maxDurationMs: Long?,
        audioEnabled: Boolean?,
        videoCodec: String? = null,
        timelapseSpeed: Double? = null,
        composite: ApiCompositeConfig? = null,
    ) {
        // Timelapse (F3.2) is video-only by nature; the capture-rate path
        // requires no audio source.
        val speed = timelapseSpeed?.takeIf { it > 1.0 }
        val primaryDev = primaryDevice ?: run {
            sessionManager.sendError("no_camera", "Primary camera not opened", primaryCameraId)
            sessionManager.onRecordingEnded()
            return
        }
        val secondaryDev = secondaryDevice ?: run {
            sessionManager.sendError("no_camera", "Secondary camera not opened", secondaryCameraId)
            sessionManager.onRecordingEnded()
            return
        }
        if (isRecording || recordingStartPending) {
            // A second start would overwrite (and leak) the live recorders
            // and orphan the first output files.
            sessionManager.sendError(
                "recording_error", "Recording already in progress",
            )
            return
        }
        recordingStartPending = true
        recordingStartAborted = false

        val dir = if (outputDirectory != null) File(outputDirectory) else context.cacheDir
        if (!dir.exists()) dir.mkdirs()

        val timestamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val primaryFile = File(dir, "VID_${timestamp}_${primaryCameraId}.mp4")
        val secondaryFile = File(dir, "VID_${timestamp}_${secondaryCameraId}.mp4")
        primaryOutputPath = primaryFile.absolutePath
        secondaryOutputPath = secondaryFile.absolutePath

        // Neither recording session is configured yet; the recorders start
        // only once both onConfigured callbacks have marked themselves ready.
        primaryRecordingSessionReady = false
        secondaryRecordingSessionReady = false

        val recordAudio = audioEnabled != false
        if (composite != null) {
            startCompositeRecording(
                composite, primaryDev, secondaryDev, dir, timestamp,
                videoBitrate, videoCodec, timelapseSpeed, maxDurationMs,
                recordAudio,
            )
            return
        }
        try {
            primaryRecorder = prepareValidatedRecorder(
                primaryDev, primaryFile, videoBitrate, isPrimary = true,
                recordAudio = recordAudio && speed == null,
                videoCodec = videoCodec, timelapseSpeed = speed,
            )
            secondaryRecorder = prepareValidatedRecorder(
                secondaryDev, secondaryFile, videoBitrate, isPrimary = false,
                recordAudio = recordAudio && speed == null,
                videoCodec = videoCodec, timelapseSpeed = speed,
            )

            createRecordingSession(primaryDev, primaryRecorder!!.surface, true)
            createRecordingSession(secondaryDev, secondaryRecorder!!.surface, false)
            // Manual max-duration auto-stop arms the same timer slot the
            // detection path uses (the detection path always passes null here
            // and arms it itself), so VideoFileReady fires through the normal
            // stopRecording path and a manual stop cancels it.
            maxDurationMs?.let { scheduleRecordingAutoStop(it) }
        } catch (e: Exception) {
            // Release whichever recorder was already prepared so a
            // half-started dual recording never leaks an encoder, and clear
            // the output paths so stopRecording cannot report phantom files.
            recordingStartPending = false
            recordingStartAborted = false
            primaryRecorder?.reset()
            primaryRecorder?.release()
            primaryRecorder = null
            secondaryRecorder?.reset()
            secondaryRecorder?.release()
            secondaryRecorder = null
            primaryOutputPath = null
            secondaryOutputPath = null
            sessionManager.sendError("recording_error", "Failed to start dual recording: ${e.message}")
            sessionManager.onRecordingEnded()
        }
    }

    /**
     * Prepares one camera's [MediaRecorder] at that camera's effective
     * resolution, then validates the full recording surface set (preview +
     * recorder + analysis? + photo?) with [validateSessionConfiguration].
     * When validation steps the resolution down, the recorder — already
     * prepared at the old size — is released and rebuilt at the new size,
     * looping until the resolution settles (it only ever decreases, so the
     * loop is bounded by the preset ladder). Runs on the primary thread.
     */
    private fun prepareValidatedRecorder(
        device: CameraDevice,
        outputFile: File,
        videoBitrate: Long?,
        isPrimary: Boolean,
        recordAudio: Boolean,
        videoCodec: String? = null,
        timelapseSpeed: Double? = null,
    ): MediaRecorder {
        val cameraId = if (isPrimary) primaryCameraId else secondaryCameraId
        while (true) {
            val resolution =
                if (isPrimary) effectivePrimaryResolution else effectiveSecondaryResolution
            val recorder =
                createMediaRecorder(
                    outputFile, resolution, videoBitrate, cameraId,
                    recordAudio, videoCodec, timelapseSpeed,
                )
            validateSessionConfiguration(device, isPrimary, recorder.surface)
            val settled =
                if (isPrimary) effectivePrimaryResolution else effectiveSecondaryResolution
            if (settled == resolution) return recorder
            // Resolution was stepped down: this recorder's surface is the
            // old size, so rebuild it before configuring the session.
            recorder.reset()
            recorder.release()
        }
    }

    override fun pauseRecording() {
        runOnPrimaryThread {
            if (!isRecording || isPaused) return@runOnPrimaryThread
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                primaryRecorder?.pause()
                secondaryRecorder?.pause()
                compositePipeline?.pause()
                // Freeze the auto-stop: capture the remaining time, then
                // cancel the wall-clock timer so the paused recording is not
                // killed when the window elapses. isPaused is set first so
                // scheduleRecordingAutoStop holds (not arms) from here on.
                pausedAtMs = SystemClock.elapsedRealtime()
                pausedAutoStopRemainingMs = recordingAutoStopAtMs
                    ?.let { (it - pausedAtMs).coerceAtLeast(0L) }
                isPaused = true
                primaryHandler.removeCallbacks(recordingAutoStopRunnable)
                recordingAutoStopAtMs = null
                sessionManager.sendStateChanged("paused")
            }
        }
    }

    override fun resumeRecording() {
        runOnPrimaryThread {
            if (!isRecording || !isPaused) return@runOnPrimaryThread
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                primaryRecorder?.resume()
                secondaryRecorder?.resume()
                compositePipeline?.resume()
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
        // Runs inline when already on the primary thread (auto-stop timer,
        // recorder info listeners, stopFrameAnalysis) so the stop stays
        // synchronous there; external callers are posted.
        runOnPrimaryThread { stopRecordingOnPrimaryThread() }
    }

    private fun stopRecordingOnPrimaryThread() {
        // Manual stop and detection auto-stop both land here: cancel any
        // pending (or pause-held) auto-stop and clear the detection marker
        // either way.
        cancelRecordingAutoStop()
        isDetectionRecording = false
        if (!isRecording) {
            // A start may still be configuring its capture sessions; mark
            // it aborted so maybeStartRecorders tears it down instead of
            // starting a recording nothing will ever stop.
            if (recordingStartPending) recordingStartAborted = true
            return
        }

        // Composited recording: one pipeline, one file, one event.
        compositePipeline?.let { pipeline ->
            val stopped = pipeline.stopAndRelease()
            compositePipeline = null
            compositePrimarySurface = null
            compositeSecondarySurface = null
            primaryRecordingSessionReady = false
            secondaryRecordingSessionReady = false
            isRecording = false
            isPaused = false
            sessionManager.onRecordingEnded()
            if (stopped) {
                compositeOutputPath?.let {
                    sessionManager.sendVideoFileReady(it, primaryCameraId)
                }
            }
            compositeOutputPath = null
            sessionManager.sendStateChanged("previewing")
            primaryDevice?.let { createPreviewSession(it, true) }
            secondaryDevice?.let { createPreviewSession(it, false) }
            return
        }

        // Per-recorder stop success: a recorder whose stop() threw wrote no
        // playable file, so VideoFileReady must not be sent for its path.
        val primaryStopped = stopRecorder(primaryRecorder)
        val secondaryStopped = stopRecorder(secondaryRecorder)
        primaryRecorder = null
        secondaryRecorder = null
        primaryRecordingSessionReady = false
        secondaryRecordingSessionReady = false
        isRecording = false
        isPaused = false
        sessionManager.onRecordingEnded()

        if (primaryStopped) {
            primaryOutputPath?.let { sessionManager.sendVideoFileReady(it, primaryCameraId) }
        }
        if (secondaryStopped) {
            secondaryOutputPath?.let { sessionManager.sendVideoFileReady(it, secondaryCameraId) }
        }
        primaryOutputPath = null
        secondaryOutputPath = null

        sessionManager.sendStateChanged("previewing")

        // Restart preview
        primaryDevice?.let { createPreviewSession(it, true) }
        secondaryDevice?.let { createPreviewSession(it, false) }
    }

    /**
     * Closes both capture sessions and keeps the devices open. A dual open
     * still in flight is made unwanted (its devices are closed, and the
     * next startPreview opens again), and so are preview configurations
     * still in flight, so neither can bring the preview back after this
     * returns. Recording configurations are left alone: an in-flight
     * recording start still has to resolve through its own callbacks.
     */
    override fun stopPreview() {
        runOnPrimaryThread {
            invalidateInFlightOpen()
            if (!isRecording && !recordingStartPending) {
                primarySessionGeneration++
                secondarySessionGeneration++
            }
            primarySession?.close()
            primarySession = null
            secondarySession?.close()
            secondarySession = null
            primaryRepeatingBuilder = null
            secondaryRepeatingBuilder = null
            sessionManager.sendStateChanged("initialized")
        }
    }

    override fun takePicture(
        cameraId: String?,
        jpegQuality: Long?,
        flashMode: String?,
        onResult: (Result<String>) -> Unit,
    ) {
        val posted = runOnPrimaryThread {
            capturePhoto(
                cameraId,
                directory = null,
                jpegQuality = jpegQuality,
                flashMode = flashMode,
                onResult = onResult,
            )
        }
        // A rejected post (primary thread already quit during release) must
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
        cameraId: String?,
        directory: String?,
        jpegQuality: Long? = null,
        flashMode: String? = null,
        onResult: (Result<String>) -> Unit,
    ) {
        // Default to primary camera if not specified; anything that is
        // neither session camera is a caller bug — silently photographing
        // the back camera for a typo'd id would be worse than failing.
        val targetId = cameraId ?: primaryCameraId
        if (targetId != primaryCameraId && targetId != secondaryCameraId) {
            onResult(
                Result.failure(
                    IllegalArgumentException(
                        "Unknown cameraId: $targetId (session cameras: " +
                            "$primaryCameraId, $secondaryCameraId)",
                    ),
                ),
            )
            return
        }
        val isPrimaryTarget = targetId == primaryCameraId

        val device = if (isPrimaryTarget) primaryDevice else secondaryDevice
        val session = if (isPrimaryTarget) primarySession else secondarySession
        val reader = if (isPrimaryTarget) primaryPhotoReader else secondaryPhotoReader

        if (device == null || session == null || reader == null) {
            onResult(Result.failure(IllegalStateException("Camera not ready: $targetId")))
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
        val photoFile = File(photoDir, "IMG_${timestamp}_${targetId}.jpg")

        pendingPhoto = onResult
        pendingPhotoPath = photoFile.absolutePath
        pendingPhotoCameraId = targetId
        // Set by onCaptureStarted once this capture's exposure begins; the
        // JPEG listeners drop any image whose timestamp does not match.
        pendingPhotoTimestamp = null
        dropEarlyPhoto()

        try {
            // Still capture into the persistent JPEG target on the running
            // multicam session — the concurrent preview/record is not torn down.
            val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
            builder.addTarget(reader.surface)
            // Stills must match what the user sees on that camera: zoom,
            // torch, and AF/AE metering regions from the live controls
            // (applyTo also picks the AF mode), not the template defaults.
            (if (isPrimaryTarget) primaryControlState else secondaryControlState)
                .applyTo(builder)
            // Computed at capture time so the rotation in effect now — not at
            // session build time — orients the JPEG.
            builder.set(CaptureRequest.JPEG_ORIENTATION, captureOrientationDegrees(targetId))
            applyOneShotFlash(
                builder,
                flashMode,
                if (isPrimaryTarget) primaryControlState else secondaryControlState,
            )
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
                        // Runs on primaryHandler. Records this capture's
                        // sensor timestamp for the JPEG listeners' identity
                        // check.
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
                        // Runs on primaryHandler (which owns the photo slot,
                        // whichever camera captured). Without this the
                        // pending photo would never clear and every later
                        // capture would be rejected as "already in progress".
                        // Identity first: a stale capture's late failure
                        // must not disarm the current capture's watchdog.
                        if (pendingPhoto !== onResult) return
                        cancelPhotoWatchdog()
                        pendingPhoto = null
                        pendingPhotoPath = null
                        pendingPhotoCameraId = null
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
                primaryHandler,
            )
            // Watchdog: the camera can drop a request without ever invoking a
            // callback. Identity-checked against this capture's callback so a
            // stale timer can never fail a newer capture.
            val watchdog = Runnable {
                if (pendingPhoto !== onResult) return@Runnable
                pendingPhoto = null
                pendingPhotoPath = null
                pendingPhotoCameraId = null
                pendingPhotoTimestamp = null
                dropEarlyPhoto()
                photoWatchdog = null
                onResult(Result.failure(IllegalStateException("Photo capture timed out")))
            }
            photoWatchdog = watchdog
            primaryHandler.postDelayed(watchdog, PHOTO_CAPTURE_TIMEOUT_MS)
        } catch (e: Exception) {
            pendingPhoto = null
            pendingPhotoPath = null
            pendingPhotoCameraId = null
            pendingPhotoTimestamp = null
            dropEarlyPhoto()
            onResult(Result.failure(e))
        }
    }

    override fun startAutoCapture(config: ApiAutoCaptureConfig) {
        runOnPrimaryThread {
            stopAutoCapture()

            if (config.type == ApiAutoCaptureType.TIMED) {
                val intervalMs = config.intervalMs ?: 3000L
                autoCaptureHandler = Handler(primaryThread.looper)
                val runnable = object : Runnable {
                    override fun run() {
                        takePicture(null, null, null) { result ->
                            result.exceptionOrNull()?.let {
                                sessionManager.sendError(
                                    "auto_capture_error",
                                    it.message ?: "Unknown",
                                )
                            }
                        }
                        autoCaptureHandler?.postDelayed(this, intervalMs)
                    }
                }
                autoCaptureRunnable = runnable
                autoCaptureHandler?.postDelayed(runnable, intervalMs)
            } else if (config.type == ApiAutoCaptureType.FRAME_INTERVAL) {
                // Counted by primaryRepeatingCaptureCallback on every
                // completed primary (back) repeating-request frame; a
                // photo fires each N frames.
                autoCaptureFrameInterval =
                    (config.frameCount ?: 30L).toInt().coerceAtLeast(1)
                autoCaptureFrameCount = 0
            }

            sessionManager.sendStateChanged("autoCapturing")
        }
    }

    override fun stopAutoCapture() {
        runOnPrimaryThread {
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
        // The TFLite model load happens synchronously inside each
        // FrameAnalyzer.configure on the primary thread, so completion is
        // cheap to surface: onReady resolves right after configuration,
        // failing when either configured analyzer's model did not load (the
        // model_load_failed error events still fire per camera).
        val posted = runOnPrimaryThread {
            val result = try {
                startFrameAnalysisOnPrimaryThread(config, flutterApi)
            } catch (e: Exception) {
                Result.failure(e)
            }
            onReady(result)
        }
        if (!posted) {
            onReady(Result.failure(IllegalStateException("Camera session released")))
        }
    }

    private fun startFrameAnalysisOnPrimaryThread(
        config: ApiFrameAnalysisConfig,
        flutterApi: DuetMediaFlutterApi,
    ): Result<Unit> {
        stopAnalyzer(frameAnalyzer, primaryHandler)
        frameAnalyzer = null
        stopAnalyzer(secondaryFrameAnalyzer, secondaryHandler)
        secondaryFrameAnalyzer = null

        // Primary is always the back camera and secondary the front (see
        // CameraSessionManager.initializeDualSession). Each selected stream
        // gets its own analyzer — FrameAnalyzer owns a per-instance
        // NativeDetector, so the two never share native state.
        val target = config.camera ?: ApiDetectionCamera.BACK
        // Photo cadence: an explicit photoIntervalMs decouples photo frequency
        // from the event debounce; unset keeps "one photo per debounced event".
        autoPhotoIntervalMs =
            config.actions?.photoIntervalMs ?: config.debounceMs ?: 3000L
        lastAutoPhotoMs = 0L
        detectionActions = config.actions
        detectionClassActions = config.classActions
            ?.associate { it.classId to it.actions } ?: emptyMap()
        detectionStreamConfig = config.stream

        // Models load asynchronously on each analyzer's worker thread (a
        // synchronous load would freeze camera callbacks for hundreds of
        // milliseconds), so a bad model no longer fails this call — it
        // degrades to motion-only and surfaces as a `model_load_failed`
        // error event. handleDetectionEvent posts itself to the primary
        // thread, so firing from the worker is safe.
        // Both cameras analysing: give the analyzers ONE worker so their
        // inferences serialize (P5.3). A single-camera target keeps its
        // own thread — there is nothing to contend with.
        val worker =
            if (target == ApiDetectionCamera.BOTH) sharedAnalysisWorker() else null

        if (target == ApiDetectionCamera.BACK || target == ApiDetectionCamera.BOTH) {
            val analyzer = FrameAnalyzer(
                flutterApi, primaryCameraId, ApiLensDirection.BACK,
                onDetectionEvent = { classId ->
                    handleDetectionEvent(ApiLensDirection.BACK, classId)
                },
                onModelLoadError = { message ->
                    sessionManager.sendError("model_load_failed", message, primaryCameraId)
                },
                sharedWorker = worker,
            )
            analyzer.configure(config)
            analyzer.thermalSkipMultiplier =
                ThermalLadder.analysisSkipMultiplier(thermalStatus, thermalEcoBias)
            frameAnalyzer = analyzer
            ensureYuvPipeline()
        } else {
            // Keep the primary reader only if a streamer still consumes it.
            releaseYuvPipelineIfIdle()
        }

        if (target == ApiDetectionCamera.FRONT || target == ApiDetectionCamera.BOTH) {
            val analyzer = FrameAnalyzer(
                flutterApi, secondaryCameraId, ApiLensDirection.FRONT,
                onDetectionEvent = { classId ->
                    handleDetectionEvent(ApiLensDirection.FRONT, classId)
                },
                onModelLoadError = { message ->
                    sessionManager.sendError("model_load_failed", message, secondaryCameraId)
                },
                sharedWorker = worker,
            )
            analyzer.configure(config)
            analyzer.thermalSkipMultiplier =
                ThermalLadder.analysisSkipMultiplier(thermalStatus, thermalEcoBias)
            secondaryFrameAnalyzer = analyzer
            ensureSecondaryYuvPipeline()
        } else {
            releaseSecondaryYuvPipelineIfIdle()
        }

        return Result.success(Unit)
    }

    // Thermal degradation (P3.2): the last applied PowerManager thermal
    // status. Primary-thread confined; late-created analyzers/streamers
    // inherit it at creation.
    private var thermalStatus = 0

    override fun onThermalStatusChanged(status: Int) {
        runOnPrimaryThread { applyThermalStatusOnPrimaryThread(status) }
    }

    /** Applies the [ThermalLadder] for [status]. Primary thread only. */
    private fun applyThermalStatusOnPrimaryThread(status: Int) {
        if (status == thermalStatus) return
        thermalStatus = status
        val skipMultiplier = ThermalLadder.analysisSkipMultiplier(status, thermalEcoBias)
        val streamMultiplier = ThermalLadder.streamIntervalMultiplier(status, thermalEcoBias)
        frameAnalyzer?.thermalSkipMultiplier = skipMultiplier
        secondaryFrameAnalyzer?.thermalSkipMultiplier = skipMultiplier
        frameStreamer?.thermalIntervalMultiplier = streamMultiplier
        secondaryFrameStreamer?.thermalIntervalMultiplier = streamMultiplier
        if (ThermalLadder.isEmergency(status)) {
            // Finalize an in-flight recording FIRST (mirrors the iOS
            // system-pressure handler): stopping the session around open
            // recorders would strand the files without a videoFileReady —
            // and the already-written footage is exactly what the user
            // wants from a thermal kill.
            if (isRecording) stopRecording()
            stopFrameAnalysis()
            stopStreaming()
        }
    }

    override fun setDetectionModel(
        modelPath: String,
        onDone: (Result<Unit>) -> Unit,
    ) {
        runOnPrimaryThread {
            val analyzers =
                listOfNotNull(frameAnalyzer, secondaryFrameAnalyzer)
            if (analyzers.isEmpty()) {
                onDone(
                    Result.failure(
                        FlutterError(
                            "no_analysis",
                            "setDetectionModel requires active frame analysis",
                            null,
                        ),
                    ),
                )
                return@runOnPrimaryThread
            }
            // Each analyzer loads on its own worker; resolve once every
            // load has landed, failing with the first error seen (the
            // failed analyzer keeps its previous model).
            var pending = analyzers.size
            var firstError: String? = null
            val lock = Any()
            for (analyzer in analyzers) {
                analyzer.setModel(modelPath) { loaded, error ->
                    val finished: Boolean
                    synchronized(lock) {
                        if (!loaded && firstError == null) firstError = error
                        pending--
                        finished = pending == 0
                    }
                    if (finished) {
                        val failure = firstError
                        onDone(
                            if (failure == null) {
                                Result.success(Unit)
                            } else {
                                Result.failure(
                                    FlutterError(
                                        "model_load_failed", failure, null,
                                    ),
                                )
                            },
                        )
                    }
                }
            }
        }
    }

    override fun setAnalysisSuspended(suspended: Boolean) {
        frameAnalyzer?.suspended = suspended
        secondaryFrameAnalyzer?.suspended = suspended
    }

    override fun stopFrameAnalysis() {
        runOnPrimaryThread {
            stopAnalyzer(frameAnalyzer, primaryHandler)
            frameAnalyzer = null
            stopAnalyzer(secondaryFrameAnalyzer, secondaryHandler)
            secondaryFrameAnalyzer = null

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

            // Keep each camera's YUV reader alive if its streamer still consumes it.
            releaseYuvPipelineIfIdle()
            releaseSecondaryYuvPipelineIfIdle()
        }
    }

    override fun startStreaming(config: ApiStreamConfig) {
        runOnPrimaryThread {
            // Honor the manual camera selection: back = primary streamer,
            // front = secondary streamer on the secondary YUV pipeline, both =
            // both concurrently (frames carry cameraId so Dart can tell them
            // apart). Each streamer takes its duration from the config (null =
            // until stopStreaming, which already stops both).
            when (config.camera ?: ApiDetectionCamera.BACK) {
                ApiDetectionCamera.BACK ->
                    startStreamer(config, defaultDurationMs = null)
                ApiDetectionCamera.FRONT ->
                    startSecondaryStreamer(config, defaultDurationMs = null)
                ApiDetectionCamera.BOTH -> {
                    startStreamer(config, defaultDurationMs = null)
                    startSecondaryStreamer(config, defaultDurationMs = null)
                }
            }
        }
    }

    override fun stopStreaming() {
        runOnPrimaryThread {
            frameStreamer?.let {
                frameStreamer = null
                it.stop()
                releaseYuvPipelineIfIdle()
            }
            secondaryFrameStreamer?.let {
                secondaryFrameStreamer = null
                it.stop()
                releaseSecondaryYuvPipelineIfIdle()
            }
        }
    }

    override fun perfStats(): Map<String, AnalyzerPerfStats> = buildMap {
        frameAnalyzer?.let { put(primaryCameraId, it.perfStats()) }
        secondaryFrameAnalyzer?.let { put(secondaryCameraId, it.perfStats()) }
    }

    override fun switchCamera(cameraId: String, onResult: (Result<Unit>) -> Unit) {
        // A dual session already runs both cameras — there is nothing to
        // switch to; the Flutter side picks which texture to feature.
        onResult(
            Result.failure(
                FlutterError(
                    "unsupported",
                    "switchCamera is not available in dual mode",
                ),
            ),
        )
    }

    override fun onPreviewSurfaceAvailable(isPrimary: Boolean) {
        runOnPrimaryThread {
            if (isPrimary) primaryPreviewSurfaceValid = true
            else secondaryPreviewSurfaceValid = true
            val device = if (isPrimary) primaryDevice else secondaryDevice
            device ?: return@runOnPrimaryThread
            // Recording-aware rebuild re-attaches the preview target to
            // whichever session type is live for that camera.
            if (isPrimary) rebuildPrimaryPreviewSession(device)
            else rebuildSecondaryPreviewSession(device)
        }
    }

    override fun onPreviewSurfaceCleanup(isPrimary: Boolean) {
        runOnPrimaryThread {
            if (isPrimary) primaryPreviewSurfaceValid = false
            else secondaryPreviewSurfaceValid = false
            val device = if (isPrimary) primaryDevice else secondaryDevice
            device ?: return@runOnPrimaryThread
            // Rebuild without the preview target: a live recording keeps
            // encoding; a plain preview tears down until the surface is
            // back. Either way the abandoned Surface is never targeted.
            if (isPrimary) rebuildPrimaryPreviewSession(device)
            else rebuildSecondaryPreviewSession(device)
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
        dispatchControl(cameraId, onResult) { isPrimary ->
            val state = if (isPrimary) primaryControlState else secondaryControlState
            if (!state.hasFlashUnit) {
                val camId = if (isPrimary) primaryCameraId else secondaryCameraId
                onResult(
                    Result.failure(
                        FlutterError("torch_unavailable", "Camera $camId has no flash unit"),
                    ),
                )
                return@dispatchControl
            }
            state.torchEnabled = enabled
            onResult(refreshRepeatingRequest(isPrimary))
        }
    }

    override fun setZoom(
        zoom: Double,
        cameraId: String?,
        rampDurationMs: Long?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) { isPrimary ->
            val controls =
                if (isPrimary) primaryControlState else secondaryControlState
            if (rampDurationMs == null || rampDurationMs <= 0) {
                zoomRampGeneration++ // an instant set cancels any ramp
                controls.setZoom(zoom)
                onResult(refreshRepeatingRequest(isPrimary))
            } else {
                startZoomRamp(controls, isPrimary, zoom, rampDurationMs)
                onResult(Result.success(Unit))
            }
        }
    }

    // Smooth zoom (F1.2): stepped CONTROL_ZOOM_RATIO interpolation on the
    // primary handler (the owner of both control states). A newer setZoom
    // bumps the generation, orphaning in-flight steps.
    private var zoomRampGeneration = 0

    /** Primary thread only. */
    private fun startZoomRamp(
        controls: CameraControlState,
        isPrimary: Boolean,
        target: Double,
        durationMs: Long,
    ) {
        val generation = ++zoomRampGeneration
        val from = controls.currentZoom.toDouble()
        val steps =
            (durationMs / ZOOM_RAMP_STEP_MS).coerceIn(1L, 120L).toInt()
        fun step(i: Int) {
            if (generation != zoomRampGeneration) return
            val t = i / steps.toDouble()
            controls.setZoom(from + (target - from) * t)
            refreshRepeatingRequest(isPrimary)
            if (i < steps) {
                primaryHandler.postDelayed({ step(i + 1) }, ZOOM_RAMP_STEP_MS)
            }
        }
        step(1)
    }

    override fun setExposureOffset(
        offset: Double,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) { isPrimary ->
            (if (isPrimary) primaryControlState else secondaryControlState)
                .setExposureOffset(offset)
            onResult(refreshRepeatingRequest(isPrimary))
        }
    }

    override fun setFocusMode(
        mode: String,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) { isPrimary ->
            (if (isPrimary) primaryControlState else secondaryControlState)
                .afLocked = mode == "locked"
            onResult(refreshRepeatingRequest(isPrimary))
        }
    }

    override fun setExposureMode(
        mode: String,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) { isPrimary ->
            (if (isPrimary) primaryControlState else secondaryControlState)
                .aeLocked = mode == "locked"
            onResult(refreshRepeatingRequest(isPrimary))
        }
    }

    override fun setFocusPoint(
        x: Double?,
        y: Double?,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) { isPrimary ->
            val state = if (isPrimary) primaryControlState else secondaryControlState
            if (x == null || y == null) {
                // Reset: clear regions, back to continuous auto-focus.
                state.afRegions = null
                onResult(refreshRepeatingRequest(isPrimary))
                return@dispatchControl
            }
            val region = state.meteringRectangle(
                x, y, sessionManager.displayRotationDegrees,
            )
            if (region == null) {
                val camId = if (isPrimary) primaryCameraId else secondaryCameraId
                onResult(
                    Result.failure(
                        FlutterError(
                            "focus_unsupported",
                            "Camera $camId reports no active array size",
                        ),
                    ),
                )
                return@dispatchControl
            }
            state.afRegions = arrayOf(region)
            val refreshed = refreshRepeatingRequest(isPrimary)
            if (refreshed.isSuccess) triggerAfScan(isPrimary)
            onResult(refreshed)
        }
    }

    override fun setExposurePoint(
        x: Double?,
        y: Double?,
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
    ) {
        dispatchControl(cameraId, onResult) { isPrimary ->
            val state = if (isPrimary) primaryControlState else secondaryControlState
            if (x == null || y == null) {
                state.aeRegions = null
                onResult(refreshRepeatingRequest(isPrimary))
                return@dispatchControl
            }
            val region = state.meteringRectangle(
                x, y, sessionManager.displayRotationDegrees,
            )
            if (region == null) {
                val camId = if (isPrimary) primaryCameraId else secondaryCameraId
                onResult(
                    Result.failure(
                        FlutterError(
                            "exposure_unsupported",
                            "Camera $camId reports no active array size",
                        ),
                    ),
                )
                return@dispatchControl
            }
            state.aeRegions = arrayOf(region)
            onResult(refreshRepeatingRequest(isPrimary))
        }
    }

    /**
     * Shared dispatch for the capture-control methods: resolves [cameraId]
     * to a camera (null = primary, per the host-API contract) and hops onto
     * the primary thread, the owner of all control state. [block] must
     * resolve [onResult] exactly once; a thrown exception before it resolves
     * is converted into a failure here. A rejected post (session released)
     * also resolves.
     */
    private fun dispatchControl(
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
        block: (isPrimary: Boolean) -> Unit,
    ) {
        val isPrimary = when (cameraId) {
            null, primaryCameraId -> true
            secondaryCameraId -> false
            else -> {
                onResult(
                    Result.failure(
                        FlutterError(
                            "invalid_camera_id",
                            "Camera $cameraId is not part of this session " +
                                "(primary: $primaryCameraId, secondary: $secondaryCameraId)",
                        ),
                    ),
                )
                return
            }
        }
        val posted = runOnPrimaryThread {
            try {
                block(isPrimary)
            } catch (e: Exception) {
                onResult(Result.failure(e))
            }
        }
        if (!posted) {
            onResult(Result.failure(IllegalStateException("Camera session released")))
        }
    }

    /**
     * Re-applies the stored control state to the target camera's live
     * repeating request. Success when no repeating request is live yet —
     * the state is then picked up by the next session (re)build, which also
     * runs [CameraControlState.applyTo]. Primary-thread-confined.
     */
    private fun refreshRepeatingRequest(isPrimary: Boolean): Result<Unit> {
        val session = if (isPrimary) primarySession else secondarySession
        val builder = if (isPrimary) primaryRepeatingBuilder else secondaryRepeatingBuilder
        if (session == null || builder == null) return Result.success(Unit)
        val state = if (isPrimary) primaryControlState else secondaryControlState
        return try {
            state.applyTo(builder)
            session.setRepeatingRequest(
                builder.build(),
                if (isPrimary) primaryRepeatingCaptureCallback else null,
                primaryHandler,
            )
            Result.success(Unit)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    /**
     * Fires a one-shot AF_TRIGGER_START capture from the target camera's
     * live repeating builder so AF_MODE_AUTO actually scans the freshly set
     * regions; the trigger key is reset to IDLE immediately so later
     * repeating rebuilds never re-trigger. Best-effort: a failed trigger
     * only delays refocus, the regions themselves are already applied.
     */
    private fun triggerAfScan(isPrimary: Boolean) {
        val session = (if (isPrimary) primarySession else secondarySession) ?: return
        val builder =
            (if (isPrimary) primaryRepeatingBuilder else secondaryRepeatingBuilder) ?: return
        try {
            builder.set(
                CaptureRequest.CONTROL_AF_TRIGGER,
                CameraMetadata.CONTROL_AF_TRIGGER_START,
            )
            session.capture(builder.build(), null, primaryHandler)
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
        // Fully async (P3.1): the teardown is posted onto the primary
        // camera thread — the owner of all shared session state — and
        // [onReleased] fires there once it completes (both devices'
        // close() have returned, so reopening either id is as safe as it
        // was behind the old joins). The caller is never blocked: the
        // historical join(2000)x2 + 300 ms quit delays ran on the MAIN
        // thread during re-init (createTextures -> dispose), freezing the
        // UI for the whole mode switch. The quits are posted from inside
        // the teardown block so everything teardown itself posts (Camera2
        // close callbacks on primaryHandler, the secondary analyzer's
        // close on secondaryHandler) is queued before either looper quits;
        // the threads then die on their own, unjoined.
        val posted = runOnPrimaryThread {
            try {
                releaseOnPrimaryThread()
            } finally {
                // Delay the quits behind any async Camera2 close callbacks
                // (calling quitSafely() immediately can drop a late
                // callback — "sending message to a dead thread").
                val quitDelayMs =
                    if (unsettledOpens > 0) OPEN_TIMEOUT_MS else 300L
                primaryHandler.postDelayed(
                    { primaryThread.quitSafely() }, quitDelayMs,
                )
                secondaryHandler.postDelayed(
                    { secondaryThread.quitSafely() }, quitDelayMs,
                )
                onReleased()
            }
        }
        // A dead looper (already released) means there is nothing left to
        // tear down — complete immediately rather than never.
        if (!posted) onReleased()
    }

    /**
     * The body of [release], confined to the primary camera thread. Marks
     * the session released and makes any open still in flight unwanted, so
     * a device that arrives afterwards is closed rather than bound.
     */
    private fun releaseOnPrimaryThread() {
        released = true
        invalidateInFlightOpen()
        stopAutoCapture()
        cancelRecordingAutoStop()
        isDetectionRecording = false
        detectionActions = null
        detectionClassActions = emptyMap()
        detectionStreamConfig = null
        stopAnalyzer(frameAnalyzer, primaryHandler)
        frameAnalyzer = null
        stopAnalyzer(secondaryFrameAnalyzer, secondaryHandler)
        secondaryFrameAnalyzer = null
        frameStreamer?.stop()
        frameStreamer = null
        secondaryFrameStreamer?.stop()
        secondaryFrameStreamer = null
        analysisReader?.close()
        analysisReader = null
        secondaryAnalysisReader?.close()
        secondaryAnalysisReader = null
        if (isRecording) {
            stopRecorder(primaryRecorder)
            stopRecorder(secondaryRecorder)
            primaryRecorder = null
            secondaryRecorder = null
            compositePipeline?.stopAndRelease()
            compositePipeline = null
            compositePrimarySurface = null
            compositeSecondarySurface = null
            compositeOutputPath = null
            primaryRecordingSessionReady = false
            secondaryRecordingSessionReady = false
            isRecording = false
            sessionManager.onRecordingEnded()
        }
        abandonPendingRecordingStart()
        primarySession?.close()
        secondarySession?.close()
        primarySession = null
        secondarySession = null
        primaryRepeatingBuilder = null
        secondaryRepeatingBuilder = null
        primaryPhotoReader?.close()
        secondaryPhotoReader?.close()
        primaryPhotoReader = null
        secondaryPhotoReader = null
        cancelPhotoWatchdog()
        pendingPhoto = null
        pendingPhotoPath = null
        pendingPhotoCameraId = null
        pendingPhotoTimestamp = null
        dropEarlyPhoto()
        primaryDevice?.close()
        secondaryDevice?.close()
        primaryDevice = null
        secondaryDevice = null
    }

    // -------------------------------------------------------------------------
    // Private helpers
    // -------------------------------------------------------------------------

    /**
     * Confinement helper: runs [block] on the primary camera thread, the
     * owner of all shared session state. Executes inline when already on it —
     * timer runnables, primary Camera2 callbacks, recorder listeners, and
     * primary-analyzer detection events land here, and e.g. an
     * auto-stop-triggered [stopRecording] must stay synchronous rather than
     * be re-posted (which could reorder it behind later work). Otherwise
     * posts to [primaryHandler], catching exceptions there and reporting them
     * through the event channel (they used to surface via the plugin
     * executor's catch). Returns false when the post was rejected because the
     * primary thread already quit (session released); callers holding a
     * completion callback must then fail it inline.
     */
    private fun runOnPrimaryThread(block: () -> Unit): Boolean {
        if (Looper.myLooper() == primaryHandler.looper) {
            block()
            return true
        }
        return primaryHandler.post {
            try {
                block()
            } catch (e: Exception) {
                sessionManager.sendError(
                    "operation_error",
                    e.message ?: "Unknown error",
                )
            }
        }
    }

    /**
     * Rebuilds the primary camera preview session, including the analysis
     * [ImageReader] surface when frame analysis is active.
     *
     * A recording start whose sessions are still configuring counts as a
     * recording here: a preview session built over it would supersede the
     * recording configuration and abort the start.
     */
    private fun rebuildPrimaryPreviewSession(device: CameraDevice) {
        // During a live recording the rebuilt session must keep feeding the
        // recorder surface — a preview-only session would starve the
        // MediaRecorder and corrupt the file (stop() would throw "no data").
        // A composite recording (F3.1) feeds the composer surface instead;
        // dropping it would freeze that camera's half of the composition.
        val compositeSurface = compositePrimarySurface
        val recorder = primaryRecorder
        val recording = isRecording || recordingStartPending
        if (recording && compositeSurface != null) {
            createRecordingSession(device, compositeSurface, true)
        } else if (recording && recorder != null) {
            createRecordingSession(device, recorder.surface, true)
        } else {
            createPreviewSession(device, true)
        }
    }

    /** Secondary-camera twin of [rebuildPrimaryPreviewSession]. */
    private fun rebuildSecondaryPreviewSession(device: CameraDevice) {
        val compositeSurface = compositeSecondarySurface
        val recorder = secondaryRecorder
        val recording = isRecording || recordingStartPending
        if (recording && compositeSurface != null) {
            createRecordingSession(device, compositeSurface, false)
        } else if (recording && recorder != null) {
            createRecordingSession(device, recorder.surface, false)
        } else {
            createPreviewSession(device, false)
        }
    }

    /**
     * Drops a recording start that can no longer complete because a camera
     * it was configuring on is gone (device lost, session released):
     * releases the prepared, never-started recorders or composite
     * pipeline, deletes the empty output files, clears the start flags and
     * tells the session manager no recording is coming. Unlike
     * [cancelRecordingStart] it rebuilds no preview, since there is no
     * device to rebuild it on. No-op unless a start is pending, and never
     * touches a recording that is already live.
     */
    private fun abandonPendingRecordingStart() {
        if (!recordingStartPending || isRecording) return
        recordingStartPending = false
        recordingStartAborted = false
        isDetectionRecording = false
        cancelRecordingAutoStop()
        primaryRecordingSessionReady = false
        secondaryRecordingSessionReady = false
        stopRecorder(primaryRecorder)
        stopRecorder(secondaryRecorder)
        primaryRecorder = null
        secondaryRecorder = null
        compositePipeline?.abandonAndRelease()
        compositePipeline = null
        compositePrimarySurface = null
        compositeSecondarySurface = null
        compositeOutputPath?.let { File(it).delete() }
        compositeOutputPath = null
        primaryOutputPath?.let { File(it).delete() }
        secondaryOutputPath?.let { File(it).delete() }
        primaryOutputPath = null
        secondaryOutputPath = null
        sessionManager.onRecordingEnded()
    }

    /**
     * Full-session teardown for a camera lost mid-session (disconnect or
     * device error after the open settled). One camera of a multicam session
     * is useless half-alive, so BOTH sides are torn down coherently and the
     * session returns to the "initialized" state for Dart to re-arm via
     * startPreview().
     *
     * Event order contract (one error + one terminal state event for the
     * pair):
     *   1. Any salvageable recording finalizes first through the normal
     *      stopRecording path — VideoFileReady fires per recorder whose
     *      stop() succeeded. Its transient "previewing" state event may
     *      precede the events below; the terminal event is authoritative.
     *   2. The error event tells Dart WHY the session died.
     *   3. stateChanged("initialized") — sent last — tells Dart the session
     *      must be re-armed (startPreview) before further use.
     *
     * Runs on [primaryHandler] (Camera2 device callbacks are delivered
     * there), mutating only primary-owned state; the secondary analyzer's
     * native close stays posted on [secondaryHandler] per the analyzer
     * teardown contract.
     *
     * Only a currently bound camera tears the session down: a callback for
     * a device that is neither [primaryDevice] nor [secondaryDevice] (one
     * already replaced or closed) only closes that device.
     */
    private fun handleDualDeviceLost(
        lostCamera: CameraDevice,
        errorCode: String,
        errorMessage: String,
        lostCameraId: String,
    ) {
        if (lostCamera !== primaryDevice && lostCamera !== secondaryDevice) {
            lostCamera.close()
            return
        }
        // Null the device fields first so stopRecording's preview rebuild
        // no-ops, keeping the surviving device usable for recorder shutdown
        // (its capture session is still alive) before it is closed below.
        val survivor = if (lostCamera === primaryDevice) secondaryDevice else primaryDevice
        primaryDevice = null
        secondaryDevice = null

        if (isRecording) {
            // Normal stop path: finalizes the files and fires VideoFileReady
            // for each recorder that had data.
            stopRecordingOnPrimaryThread()
        }
        abandonPendingRecordingStart()

        primarySession?.close()
        primarySession = null
        secondarySession?.close()
        secondarySession = null
        primaryRepeatingBuilder = null
        secondaryRepeatingBuilder = null

        // Stop analyzers/streamers via the normal teardown helpers (the
        // posted-close contract for analyzers is preserved).
        stopAnalyzer(frameAnalyzer, primaryHandler)
        frameAnalyzer = null
        stopAnalyzer(secondaryFrameAnalyzer, secondaryHandler)
        secondaryFrameAnalyzer = null
        frameStreamer?.stop()
        frameStreamer = null
        secondaryFrameStreamer?.stop()
        secondaryFrameStreamer = null
        analysisReader?.close()
        analysisReader = null
        secondaryAnalysisReader?.close()
        secondaryAnalysisReader = null

        stopAutoCapture()
        cancelRecordingAutoStop()
        isDetectionRecording = false
        detectionActions = null
        detectionClassActions = emptyMap()
        detectionStreamConfig = null

        primaryPhotoReader?.close()
        primaryPhotoReader = null
        secondaryPhotoReader?.close()
        secondaryPhotoReader = null
        cancelPhotoWatchdog()
        // Resolve (not drop) any in-flight takePicture so its Dart future
        // never hangs.
        pendingPhoto?.let { callback ->
            pendingPhoto = null
            pendingPhotoPath = null
            pendingPhotoCameraId = null
            pendingPhotoTimestamp = null
            dropEarlyPhoto()
            callback(Result.failure(IllegalStateException("Camera lost: $errorMessage")))
        }

        lostCamera.close()
        survivor?.close()

        // Error FIRST (the cause), then the terminal state — see the KDoc.
        sessionManager.sendError(errorCode, errorMessage, lostCameraId)
        sessionManager.sendStateChanged("initialized")
    }

    /**
     * Executes every enabled detection action for one debounced detection
     * event. Shared by both per-stream analyzers, which fire it on the
     * detecting camera's callback thread; every action touches primary-owned
     * shared state, so secondary-camera events hop to the primary thread
     * (primary-camera events already arrive there and run inline).
     * Each analyzer debounces independently, so with
     * [ApiDetectionCamera.BOTH] the two streams can each fire within the
     * other's debounce window; the session-level guards (auto-photo debounce,
     * single in-flight photo, detection-recording marker, streamer
     * extend-instead-of-restart) absorb the overlap.
     */
    private fun handleDetectionEvent(
        sourceLens: ApiLensDirection,
        classId: Long,
    ) {
        runOnPrimaryThread {
            handleDetectionEventOnPrimaryThread(sourceLens, classId)
        }
    }

    private fun handleDetectionEventOnPrimaryThread(
        sourceLens: ApiLensDirection,
        classId: Long,
    ) {
        // The winning class picks its per-class override (F2.4); classes
        // without one use the config-level default set.
        val actions =
            detectionClassActions[classId] ?: detectionActions ?: return
        val sourceCameraId =
            if (sourceLens == ApiLensDirection.FRONT) secondaryCameraId else primaryCameraId

        if (actions.takePhoto == true) {
            val now = SystemClock.elapsedRealtime()
            if (now - lastAutoPhotoMs >= autoPhotoIntervalMs) {
                lastAutoPhotoMs = now
                // Photograph the camera that detected, not the default primary.
                capturePhoto(
                    sourceCameraId,
                    actions.photoOutputDirectory,
                    actions.photoJpegQuality,
                ) {}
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
            // Stream the camera that detected; with `both` analyzing, each
            // lens drives its own streamer concurrently.
            val streamer =
                if (sourceLens == ApiLensDirection.FRONT) secondaryFrameStreamer
                else frameStreamer
            if (streamer != null && streamer.isStreaming) {
                // Each debounced re-detection extends the auto-stop.
                streamer.extend()
            } else if (sourceLens == ApiLensDirection.FRONT) {
                startSecondaryStreamer(
                    detectionStreamConfig,
                    FrameStreamer.DETECTION_STREAM_DURATION_MS,
                )
            } else {
                startStreamer(
                    detectionStreamConfig,
                    FrameStreamer.DETECTION_STREAM_DURATION_MS,
                )
            }
        }
    }

    /**
     * (Re)arms the shared recording auto-stop slot on [primaryHandler] to
     * fire in [delayMs]. Used directly by manual recordings (maxDurationMs)
     * and via [scheduleDetectionRecordingAutoStop] by detection recordings.
     * A null delay arms nothing (any stale timer is still cancelled).
     * While the recording is paused the delay is held as the resume
     * remainder instead of arming a wall-clock timer — a detection event
     * landing mid-pause must not schedule a stop that kills the paused
     * recording.
     */
    private fun scheduleRecordingAutoStop(delayMs: Long?) {
        primaryHandler.removeCallbacks(recordingAutoStopRunnable)
        if (isPaused) {
            recordingAutoStopAtMs = null
            pausedAutoStopRemainingMs = delayMs
            return
        }
        recordingAutoStopAtMs = delayMs?.let { SystemClock.elapsedRealtime() + it }
        delayMs?.let { primaryHandler.postDelayed(recordingAutoStopRunnable, it) }
    }

    /** Cancels any armed or pause-held recording auto-stop. */
    private fun cancelRecordingAutoStop() {
        primaryHandler.removeCallbacks(recordingAutoStopRunnable)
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
     * Starts (or reconfigures) the [FrameStreamer] on the primary camera and
     * makes sure the shared YUV pipeline feeds it — in pass-through mode when
     * analysis is inactive.
     */
    private fun startStreamer(config: ApiStreamConfig?, defaultDurationMs: Long?) {
        val existing = frameStreamer
        if (existing != null) {
            existing.start(config, defaultDurationMs)
            return
        }
        val streamer = FrameStreamer(
            flutterApi = sessionManager.flutterApi,
            cameraId = primaryCameraId,
            rotationDegrees = sensorOrientation(primaryCameraId),
            timerHandler = primaryHandler,
            onAutoStop = {
                // Runs on primaryHandler once durationMs elapses without a
                // re-detection extending the window.
                frameStreamer = null
                releaseYuvPipelineIfIdle()
            },
        )
        streamer.thermalIntervalMultiplier =
            ThermalLadder.streamIntervalMultiplier(thermalStatus, thermalEcoBias)
        streamer.start(config, defaultDurationMs)
        frameStreamer = streamer
        ensureYuvPipeline()
    }

    /**
     * Starts (or reconfigures) the [FrameStreamer] on the secondary (front)
     * camera and makes sure the secondary YUV pipeline feeds it — in
     * pass-through mode when front analysis is inactive.
     */
    private fun startSecondaryStreamer(config: ApiStreamConfig?, defaultDurationMs: Long?) {
        val existing = secondaryFrameStreamer
        if (existing != null) {
            existing.start(config, defaultDurationMs)
            return
        }
        val streamer = FrameStreamer(
            flutterApi = sessionManager.flutterApi,
            cameraId = secondaryCameraId,
            rotationDegrees = sensorOrientation(secondaryCameraId),
            // The timer lives on primaryHandler — the owner of the streamer
            // fields — so an auto-stop can never race a concurrent extend()
            // from a detection event (both run on the primary thread). The
            // secondary frame path reads the streamer's @Volatile isStreaming
            // flag, which needs no timer-thread affinity.
            timerHandler = primaryHandler,
            onAutoStop = {
                // Runs on primaryHandler once durationMs elapses without a
                // re-detection extending the window.
                secondaryFrameStreamer = null
                releaseSecondaryYuvPipelineIfIdle()
            },
        )
        streamer.thermalIntervalMultiplier =
            ThermalLadder.streamIntervalMultiplier(thermalStatus, thermalEcoBias)
        streamer.start(config, defaultDurationMs)
        secondaryFrameStreamer = streamer
        ensureSecondaryYuvPipeline()
    }

    /**
     * Creates the shared low-resolution YUV [ImageReader] on the primary
     * camera — frame analysis and streaming both consume it, gated
     * independently per frame — and rebuilds the primary capture session to
     * include its surface. No-op when the reader already exists (the listener
     * reads the consumer fields live, so reconfiguration needs no rebuild).
     */
    private fun ensureYuvPipeline() {
        if (analysisReader != null) return
        val reader = ImageReader.newInstance(
            320, 240, ImageFormat.YUV_420_888, 2,
        )
        // Reusable plane buffers, confined to the primary camera thread (this
        // listener's delivery handler). Sized on the first consumed frame and
        // grown only if a later frame's plane is larger (both consumers index
        // via width/height/strides, never via array length, so a larger
        // buffer is harmless). Reuse across frames is safe because both
        // consumers are done with the arrays before the listener returns:
        // the analyzer's native call is synchronous, and the streamer packs
        // what it needs into its own staging buffer inside streamYuvFrame.
        var yBytes = ByteArray(0)
        var uBytes = ByteArray(0)
        var vBytes = ByteArray(0)
        reader.setOnImageAvailableListener({ imgReader ->
            val image = imgReader.acquireLatestImage() ?: return@setOnImageAvailableListener
            try {
                // Gate both consumers before copying so skipped frames cost
                // nothing. The streamer paces itself by wall clock,
                // independent of the analyzer's skip counter.
                val analyzer = frameAnalyzer
                val streamer = frameStreamer
                val analyze = analyzer != null && analyzer.shouldAnalyze()
                val stream = streamer != null && streamer.shouldStream()
                if (analyze || stream) {
                    val yPlane = image.planes[0]
                    val uPlane = image.planes[1]
                    val vPlane = image.planes[2]
                    val ySize = yPlane.buffer.remaining()
                    val uSize = uPlane.buffer.remaining()
                    val vSize = vPlane.buffer.remaining()
                    if (yBytes.size < ySize) yBytes = ByteArray(ySize)
                    if (uBytes.size < uSize) uBytes = ByteArray(uSize)
                    if (vBytes.size < vSize) vBytes = ByteArray(vSize)
                    yPlane.buffer.get(yBytes, 0, ySize)
                    uPlane.buffer.get(uBytes, 0, uSize)
                    vPlane.buffer.get(vBytes, 0, vSize)
                    if (analyze) {
                        analyzer!!.analyzeYuvFrame(
                            yBytes, uBytes, vBytes,
                            image.width, image.height,
                            yPlane.rowStride, uPlane.rowStride, uPlane.pixelStride,
                        )
                    }
                    if (stream) {
                        streamer!!.streamYuvFrame(
                            yBytes, uBytes, vBytes,
                            image.width, image.height,
                            yPlane.rowStride, uPlane.rowStride, uPlane.pixelStride,
                        )
                    }
                }
            } finally {
                image.close()
            }
        }, primaryHandler)

        analysisReader = reader

        // Rebuild the primary capture session to include the analysis surface
        primaryDevice?.let {
            rebuildPrimaryPreviewSession(it)
        }
    }

    /**
     * Closes the shared YUV reader and rebuilds the primary session once
     * neither the analyzer nor a streamer consumes it.
     */
    private fun releaseYuvPipelineIfIdle() {
        if (frameAnalyzer != null || frameStreamer != null) return
        val hadReader = analysisReader != null
        analysisReader?.close()
        analysisReader = null

        if (hadReader && primaryDevice != null) {
            primaryDevice?.let { rebuildPrimaryPreviewSession(it) }
        }
    }

    /**
     * Creates the shared low-resolution YUV [ImageReader] on the secondary
     * (front) camera — frame analysis and streaming both consume it, gated
     * independently per frame — and rebuilds the secondary capture session to
     * include its surface. No-op when the reader already exists (the listener
     * reads the consumer fields live, so reconfiguration needs no rebuild).
     */
    private fun ensureSecondaryYuvPipeline() {
        if (secondaryAnalysisReader != null) return
        val reader = ImageReader.newInstance(
            320, 240, ImageFormat.YUV_420_888, 2,
        )
        // Reusable plane buffers, confined to the SECONDARY camera thread
        // (this listener's delivery handler) — distinct from the primary
        // listener's buffers, so the two readers never share state. Sized on
        // the first consumed frame and grown only if a later frame's plane is
        // larger (both consumers index via width/height/strides, never via
        // array length, so a larger buffer is harmless). Reuse across frames
        // is safe because both consumers are done with the arrays before the
        // listener returns: the analyzer's native call is synchronous, and
        // the streamer packs what it needs into its own staging buffer
        // inside streamYuvFrame.
        var yBytes = ByteArray(0)
        var uBytes = ByteArray(0)
        var vBytes = ByteArray(0)
        reader.setOnImageAvailableListener({ imgReader ->
            val image = imgReader.acquireLatestImage() ?: return@setOnImageAvailableListener
            try {
                // Gate both consumers before copying so skipped frames cost
                // nothing. The streamer paces itself by wall clock,
                // independent of the analyzer's skip counter.
                val analyzer = secondaryFrameAnalyzer
                val streamer = secondaryFrameStreamer
                val analyze = analyzer != null && analyzer.shouldAnalyze()
                val stream = streamer != null && streamer.shouldStream()
                if (analyze || stream) {
                    val yPlane = image.planes[0]
                    val uPlane = image.planes[1]
                    val vPlane = image.planes[2]
                    val ySize = yPlane.buffer.remaining()
                    val uSize = uPlane.buffer.remaining()
                    val vSize = vPlane.buffer.remaining()
                    if (yBytes.size < ySize) yBytes = ByteArray(ySize)
                    if (uBytes.size < uSize) uBytes = ByteArray(uSize)
                    if (vBytes.size < vSize) vBytes = ByteArray(vSize)
                    yPlane.buffer.get(yBytes, 0, ySize)
                    uPlane.buffer.get(uBytes, 0, uSize)
                    vPlane.buffer.get(vBytes, 0, vSize)
                    if (analyze) {
                        analyzer!!.analyzeYuvFrame(
                            yBytes, uBytes, vBytes,
                            image.width, image.height,
                            yPlane.rowStride, uPlane.rowStride, uPlane.pixelStride,
                        )
                    }
                    if (stream) {
                        streamer!!.streamYuvFrame(
                            yBytes, uBytes, vBytes,
                            image.width, image.height,
                            yPlane.rowStride, uPlane.rowStride, uPlane.pixelStride,
                        )
                    }
                }
            } finally {
                image.close()
            }
        }, secondaryHandler)

        secondaryAnalysisReader = reader

        // Rebuild the secondary capture session to include the analysis surface
        secondaryDevice?.let { rebuildSecondaryPreviewSession(it) }
    }

    /**
     * Closes the secondary YUV reader and rebuilds the secondary session once
     * neither the front analyzer nor a front streamer consumes it.
     */
    private fun releaseSecondaryYuvPipelineIfIdle() {
        if (secondaryFrameAnalyzer != null || secondaryFrameStreamer != null) return
        val hadReader = secondaryAnalysisReader != null
        secondaryAnalysisReader?.close()
        secondaryAnalysisReader = null

        if (hadReader && secondaryDevice != null) {
            secondaryDevice?.let { rebuildSecondaryPreviewSession(it) }
        }
    }

    /**
     * Stops [analyzer] and posts its native teardown onto [handler] — the
     * same handler that runs its frames — so the detector close is strictly
     * ordered after any in-flight [FrameAnalyzer.analyzeYuvFrame] call (see
     * the [FrameAnalyzer.stop]/[FrameAnalyzer.close] contract).
     */
    private fun stopAnalyzer(analyzer: FrameAnalyzer?, handler: Handler) {
        if (analyzer == null) return
        analyzer.stop()
        handler.post { analyzer.close() }
        // Retire the shared worker once neither analyzer needs it. Posted
        // to the same worker so it lands after both closes.
        if (frameAnalyzer == null && secondaryFrameAnalyzer == null) {
            releaseSharedAnalysisWorker()
        }
    }

    // Single worker shared by both analyzers when analysing BOTH cameras
    // (roadmap P5.3), so their inferences serialize rather than running
    // two 4-thread XNNPACK pools against 8 cores.
    private var sharedAnalysisThread: HandlerThread? = null

    /** Starts (once) and returns the shared analysis worker. */
    private fun sharedAnalysisWorker(): Handler {
        val existing = sharedAnalysisThread
        if (existing != null) return Handler(existing.looper)
        val thread = HandlerThread("FrameAnalysis-dual").apply { start() }
        sharedAnalysisThread = thread
        return Handler(thread.looper)
    }

    /** Quits the shared worker after the analyzers' closes have run. */
    private fun releaseSharedAnalysisWorker() {
        val thread = sharedAnalysisThread ?: return
        sharedAnalysisThread = null
        Handler(thread.looper).post { thread.quitSafely() }
    }

    /** Cancels any armed photo-capture watchdog (always on [primaryHandler]). */
    private fun cancelPhotoWatchdog() {
        photoWatchdog?.let { primaryHandler.removeCallbacks(it) }
        photoWatchdog = null
    }

    /**
     * Orientation (degrees) for JPEG stills and recording orientation hints,
     * per the Camera2 orientation contract:
     * back `(sensor - display + 360) % 360`, front `(sensor + display) % 360`
     * (mirrored). Reads the current display rotation so output renders
     * upright for the rotation in effect when the capture starts.
     */
    private fun captureOrientationDegrees(cameraId: String): Int {
        val facingFront = try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            cm.getCameraCharacteristics(cameraId).get(CameraCharacteristics.LENS_FACING) ==
                CameraCharacteristics.LENS_FACING_FRONT
        } catch (_: Exception) {
            // Secondary is always the front camera (see
            // CameraSessionManager.initializeDualSession).
            cameraId == secondaryCameraId
        }
        // Camera2/CameraX relative-rotation formula (and the contract
        // documented on onDeviceOrientationChanged):
        //   back:  (sensor - display + 360) % 360
        //   front: (sensor + display) % 360
        val display = sessionManager.displayRotationDegrees
        val sensor = sensorOrientation(cameraId).toInt()
        return if (facingFront) {
            (sensor + display) % 360
        } else {
            (sensor - display + 360) % 360
        }
    }

    /** The given camera's [CameraCharacteristics] (camera-service lookup). */
    private fun characteristics(camId: String): CameraCharacteristics {
        val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        return cm.getCameraCharacteristics(camId)
    }

    /** Sensor orientation reported for the camera's texture (degrees). */
    private fun sensorOrientation(cameraId: String): Long {
        return try {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            (cm.getCameraCharacteristics(cameraId)
                .get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0).toLong()
        } catch (_: Exception) {
            0L
        }
    }

    /**
     * Creates the per-camera persistent JPEG readers (once), sized to each
     * camera's effective resolution. NOT recreated after
     * [validateSessionConfiguration] drops one — a configuration the device
     * rejected once stays rejected for this session.
     */
    private fun setupPhotoReaders() {
        if (primaryPhotoReader == null) {
            primaryPhotoReader =
                createPhotoReader(effectivePrimaryResolution, primaryCameraId)
        }
        if (secondaryPhotoReader == null) {
            secondaryPhotoReader =
                createPhotoReader(effectiveSecondaryResolution, secondaryCameraId)
        }
    }

    private fun createPhotoReader(res: Size, camId: String): ImageReader {
        val reader = ImageReader.newInstance(res.width, res.height, ImageFormat.JPEG, 2)
        // Both readers' listeners run on primaryHandler: they resolve the
        // shared pendingPhoto slot, which the primary thread owns.
        reader.setOnImageAvailableListener({ r ->
            val image = r.acquireLatestImage() ?: return@setOnImageAvailableListener
            // Capture identity: both readers share the single pending slot,
            // so only the image from the targeted camera whose sensor
            // timestamp matches the pending capture's onCaptureStarted may
            // resolve it. The other camera's frame, or a late JPEG from an
            // earlier timed-out capture, is dropped and the watchdog stays
            // armed. A JPEG that beats its own onCaptureStarted is held
            // until that callback can check it (see earlyPhotoImage).
            if (pendingPhoto == null || pendingPhotoCameraId != camId) {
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
            deliverPhoto(image, camId)
        }, primaryHandler)
        return reader
    }

    /**
     * Whether [device] supports a session over [surfaces], per
     * [CameraDevice.isSessionConfigurationSupported]. Devices that cannot
     * answer the query (it may throw [UnsupportedOperationException] etc.)
     * report `true` — i.e. proceed optimistically, exactly as before the
     * validation existed, and let onConfigureFailed catch real failures.
     */
    private fun isSessionSupported(device: CameraDevice, surfaces: List<Surface>): Boolean {
        return try {
            val config = SessionConfiguration(
                SessionConfiguration.SESSION_REGULAR,
                surfaces.map { OutputConfiguration(it) },
                { runnable -> runnable.run() },
                object : CameraCaptureSession.StateCallback() {
                    // Never invoked: the configuration is only queried.
                    override fun onConfigured(session: CameraCaptureSession) {}
                    override fun onConfigureFailed(session: CameraCaptureSession) {}
                },
            )
            device.isSessionConfigurationSupported(config)
        } catch (_: Exception) {
            true
        }
    }

    /**
     * Validates one dual camera's planned capture-session surface set before
     * configuring it — concurrent-camera stream budgets vary by device, and
     * an oversized set would otherwise die in onConfigureFailed with no
     * recovery. On an unsupported configuration the session is downgraded in
     * order of least harm, re-validating after each step:
     *   1. The persistent JPEG photo surface is dropped first (that camera's
     *      photo reader is closed and nulled, so stills report "not ready"
     *      and later rebuilds omit the surface too).
     *   2. The preview/record resolution is stepped down one preset at a
     *      time (resizing the surface producer and updating the effective
     *      resolution) until supported or the smallest preset is reached.
     * Each downgrade emits an informational error event
     * ("dual_configuration_downgraded") describing what was lost. Runs on
     * the primary thread; mutates primary-owned state, which callers
     * re-read after this returns.
     */
    private fun validateSessionConfiguration(
        device: CameraDevice,
        isPrimary: Boolean,
        recorderSurface: Surface?,
    ) {
        val cameraId = if (isPrimary) primaryCameraId else secondaryCameraId
        val producer = if (isPrimary) primarySurfaceProducer else secondarySurfaceProducer

        fun plannedSurfaces(): List<Surface> {
            val list = mutableListOf(producer.surface)
            recorderSurface?.let { list.add(it) }
            (if (isPrimary) analysisReader else secondaryAnalysisReader)
                ?.surface?.let { list.add(it) }
            (if (isPrimary) primaryPhotoReader else secondaryPhotoReader)
                ?.surface?.let { list.add(it) }
            return list
        }

        if (isSessionSupported(device, plannedSurfaces())) return

        // Step 1: drop the photo surface — stills are the least essential
        // output of a security preview/recording session.
        val photoReader = if (isPrimary) primaryPhotoReader else secondaryPhotoReader
        if (photoReader != null) {
            photoReader.close()
            if (isPrimary) primaryPhotoReader = null else secondaryPhotoReader = null
            sessionManager.sendError(
                "dual_configuration_downgraded",
                "Camera $cameraId exceeds the concurrent-camera stream budget: " +
                    "photo capture disabled for this session",
                cameraId,
            )
            if (isSessionSupported(device, plannedSurfaces())) return
        }

        // Step 2: step the resolution down one preset at a time.
        while (true) {
            val current =
                if (isPrimary) effectivePrimaryResolution else effectiveSecondaryResolution
            // Smallest preset reached and still unsupported: configure anyway
            // and let onConfigureFailed report the genuine failure.
            val lower = stepDownResolution(current) ?: return
            producer.setSize(lower.width, lower.height)
            if (isPrimary) {
                effectivePrimaryResolution = lower
            } else {
                effectiveSecondaryResolution = lower
            }
            sessionManager.sendError(
                "dual_configuration_downgraded",
                "Camera $cameraId exceeds the concurrent-camera stream budget: " +
                    "resolution stepped down to ${lower.width}x${lower.height}",
                cameraId,
            )
            if (isSessionSupported(device, plannedSurfaces())) return
        }
    }

    /**
     * (Re)builds one camera's preview session at the camera's effective
     * resolution, validating the configuration first (see
     * [validateSessionConfiguration]). The [CameraCaptureSession] state
     * callbacks are delivered on [primaryHandler] for BOTH cameras: they
     * mutate primary-owned shared state (the session fields).
     */
    private fun createPreviewSession(
        device: CameraDevice,
        isPrimary: Boolean,
    ) {
        val generation = nextSessionGeneration(isPrimary)
        // Close the old session before creating a new one.
        if (isPrimary) {
            primarySession?.close()
            primarySession = null
        } else {
            secondarySession?.close()
            secondarySession = null
        }

        // Downgrade (photo surface, then resolution) before configuring, so
        // the photo reader / producer reads below see the validated state.
        validateSessionConfiguration(device, isPrimary, recorderSurface = null)

        val surfaceValid =
            if (isPrimary) primaryPreviewSurfaceValid else secondaryPreviewSurfaceValid
        if (!surfaceValid) {
            // Flutter destroyed this producer's Surface (app backgrounded
            // with Impeller): stay torn down — the producer's
            // onSurfaceAvailable rebuilds on resume.
            if (isPrimary) primaryRepeatingBuilder = null
            else secondaryRepeatingBuilder = null
            return
        }

        // Snapshot the surfaces to guarantee the same references are used
        // for both session configuration and CaptureRequest targets.
        val surface =
            (if (isPrimary) primarySurfaceProducer else secondarySurfaceProducer).surface
        val analysisSurface =
            if (isPrimary) analysisReader?.surface else secondaryAnalysisReader?.surface
        val photoSurface =
            (if (isPrimary) primaryPhotoReader else secondaryPhotoReader)?.surface

        val surfaces = mutableListOf(surface)
        analysisSurface?.let { surfaces.add(it) }
        photoSurface?.let { surfaces.add(it) }

        device.createCaptureSession(
            surfaces,
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    if (isStaleConfiguration(generation, device, isPrimary)) {
                        session.close()
                        return
                    }
                    if (isPrimary) primarySession = session else secondarySession = session
                    try {
                        val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                        builder.addTarget(surface)
                        analysisSurface?.let { builder.addTarget(it) }
                        // Central control-state application: torch/zoom/
                        // regions (and the AF mode) survive every rebuild.
                        (if (isPrimary) primaryControlState else secondaryControlState)
                            .applyTo(builder)
                        if (isPrimary) {
                            primaryRepeatingBuilder = builder
                        } else {
                            secondaryRepeatingBuilder = builder
                        }
                        session.setRepeatingRequest(
                            builder.build(),
                            if (isPrimary) primaryRepeatingCaptureCallback else null,
                            primaryHandler,
                        )
                        if (isPrimary) {
                            sessionManager.sendStateChanged("previewing")
                        }
                    } catch (e: Exception) {
                        val camId = if (isPrimary) primaryCameraId else secondaryCameraId
                        sessionManager.sendError("session_error", "Session closed: ${e.message}", camId)
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    if (isStaleConfiguration(generation, device, isPrimary)) {
                        session.close()
                        return
                    }
                    val camId = if (isPrimary) primaryCameraId else secondaryCameraId
                    sessionManager.sendError("session_error", "Failed to configure preview", camId)
                }
            },
            primaryHandler,
        )
    }

    /**
     * Builds and prepares one camera's [MediaRecorder]. [videoBitrate]
     * (bits/second) overrides the default video encoding bitrate; values
     * below a sane minimum are coerced up so the encoder never chokes.
     * [recordAudio] false skips the audio source AND encoder entirely
     * (video-only files, no microphone access).
     */
    /**
     * Frame rate this camera's encoder declares (F3.2): the configured
     * target fps for that lens, or 30 when none was set. Recording at a
     * rate the muxer does not match plays back at the wrong speed.
     */
    private fun recordingFpsFor(cameraId: String): Double {
        val fps =
            if (cameraId == primaryCameraId) primaryTargetFps else secondaryTargetFps
        return (fps ?: DEFAULT_RECORDING_FPS).toDouble()
    }

    @SuppressLint("MissingPermission")
    private fun createMediaRecorder(
        outputFile: File,
        resolution: Size,
        videoBitrate: Long?,
        cameraId: String,
        recordAudio: Boolean,
        videoCodec: String? = null,
        timelapseSpeed: Double? = null,
    ): MediaRecorder {
        val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(context)
        } else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }
        try {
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
                // Encode at the rate this camera is actually delivering
                // (F3.2) — a 60 fps session muxed as 30 plays back at
                // half speed.
                val fps = recordingFpsFor(cameraId)
                setVideoFrameRate(fps.toInt())
                // Timelapse (F3.2): capture at fps/speed, play at fps.
                timelapseSpeed?.let { setCaptureRate(fps / it) }
                setVideoSize(resolution.width, resolution.height)
                setVideoEncoder(videoEncoderFor(videoCodec))
                if (recordAudio) {
                    setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                    setAudioEncodingBitRate(128_000)
                    setAudioSamplingRate(44_100)
                }
                // Computed at start time so the rotation in effect now — not
                // at session build time — orients the recording.
                setOrientationHint(captureOrientationDegrees(cameraId))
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
                            // The recorder already stopped writing; finish
                            // through the normal stop path so VideoFileReady
                            // still fires (for both cameras).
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
        } catch (e: Exception) {
            // A throwing configure/prepare must not leak the encoder.
            recorder.release()
            throw e
        }
        return recorder
    }

    /**
     * (Re)builds one camera's recording session. As with
     * [createPreviewSession], the state callbacks run on [primaryHandler]
     * for BOTH cameras — they mutate the recorders, recording flags, and
     * session fields, all primary-owned. The recorder surface was already
     * validated by [prepareValidatedRecorder].
     *
     * Recorder start gating: each onConfigured only marks its own readiness
     * flag; [maybeStartRecorders] starts BOTH recorders once both flags are
     * set, so the recording either starts on both cameras or — when either
     * configuration fails — aborts cleanly via [abortRecordingStart].
     */
    private fun createRecordingSession(
        device: CameraDevice,
        recorderSurface: Surface,
        isPrimary: Boolean,
    ) {
        val generation = nextSessionGeneration(isPrimary)
        if (isPrimary) {
            primarySession?.close()
            primarySession = null
            if (!isRecording) primaryRecordingSessionReady = false
        } else {
            secondarySession?.close()
            secondarySession = null
            if (!isRecording) secondaryRecordingSessionReady = false
        }

        // Snapshot the surfaces to prevent race conditions. The preview
        // target is null while its producer's Surface is destroyed (app
        // backgrounded with Impeller): the recording session then runs
        // without a preview target and the recorder keeps encoding.
        val surfaceValid =
            if (isPrimary) primaryPreviewSurfaceValid else secondaryPreviewSurfaceValid
        val previewSurface = if (surfaceValid) {
            (if (isPrimary) primarySurfaceProducer else secondarySurfaceProducer).surface
        } else {
            null
        }
        val analysisSurface =
            if (isPrimary) analysisReader?.surface else secondaryAnalysisReader?.surface
        val photoSurface =
            (if (isPrimary) primaryPhotoReader else secondaryPhotoReader)?.surface

        val surfaces = mutableListOf(recorderSurface)
        previewSurface?.let { surfaces.add(0, it) }
        analysisSurface?.let { surfaces.add(it) }
        photoSurface?.let { surfaces.add(it) }

        device.createCaptureSession(
            surfaces,
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    if (isStaleConfiguration(generation, device, isPrimary)) {
                        session.close()
                        val current = if (isPrimary) primaryDevice else secondaryDevice
                        if (current !== device) abandonPendingRecordingStart()
                        return
                    }
                    // The recording start may already have been aborted (the
                    // other camera's configuration failed and the previews
                    // were rebuilt): this late session is stale — close it
                    // and leave the rebuilt preview alone. A composite
                    // recording (F3.1) has no per-camera recorders — its
                    // pipeline is the liveness marker (the abort paths
                    // clear both).
                    val recorder = if (isPrimary) primaryRecorder else secondaryRecorder
                    if (recorder == null && compositePipeline == null) {
                        session.close()
                        return
                    }
                    if (isPrimary) primarySession = session else secondarySession = session
                    try {
                        val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD)
                        previewSurface?.let { builder.addTarget(it) }
                        builder.addTarget(recorderSurface)
                        analysisSurface?.let { builder.addTarget(it) }
                        // Central control-state application: torch/zoom/
                        // regions (and the AF mode) survive every rebuild.
                        (if (isPrimary) primaryControlState else secondaryControlState)
                            .applyTo(builder)
                        if (isPrimary) {
                            primaryRepeatingBuilder = builder
                        } else {
                            secondaryRepeatingBuilder = builder
                        }
                        session.setRepeatingRequest(
                            builder.build(),
                            if (isPrimary) primaryRepeatingCaptureCallback else null,
                            primaryHandler,
                        )

                        if (isPrimary) {
                            primaryRecordingSessionReady = true
                        } else {
                            secondaryRecordingSessionReady = true
                        }
                        maybeStartRecorders()
                    } catch (e: Exception) {
                        val camId = if (isPrimary) primaryCameraId else secondaryCameraId
                        abortRecordingStart("session_error", "Session closed: ${e.message}", camId)
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    if (isStaleConfiguration(generation, device, isPrimary)) {
                        session.close()
                        val current = if (isPrimary) primaryDevice else secondaryDevice
                        if (current !== device) abandonPendingRecordingStart()
                        return
                    }
                    // The dual recording cannot proceed with one camera dead.
                    val camId = if (isPrimary) primaryCameraId else secondaryCameraId
                    abortRecordingStart("session_error", "Failed to configure recording", camId)
                }
            },
            primaryHandler,
        )
    }

    /**
     * Starts both recorders once BOTH recording sessions have configured.
     * No-op until then (each onConfigured calls this), and a no-op repeat
     * once recording is live. If either start() throws, the whole recording
     * aborts — never one camera recording alone.
     */
    /**
     * Composited recording start (F3.1): one MediaCodec encoder, both
     * cameras rendered into it by the GL composer. The two recording
     * capture sessions target the composer's per-camera surfaces exactly
     * where the two MediaRecorder surfaces would go, so all the
     * double-ready gating, abort and auto-stop machinery is shared.
     */
    private fun startCompositeRecording(
        composite: ApiCompositeConfig,
        primaryDev: CameraDevice,
        secondaryDev: CameraDevice,
        dir: File,
        timestamp: String,
        videoBitrate: Long?,
        videoCodec: String?,
        timelapseSpeed: Double?,
        maxDurationMs: Long?,
        recordAudio: Boolean,
    ) {
        if (recordAudio && timelapseSpeed == null) {
            sessionManager.sendCaptureEvent(
                ApiCaptureEvent(
                    type = "info",
                    message = "Composite recording is video-only " +
                        "(MediaCodec engine): recording without audio",
                ),
            )
        }
        // The single output replaces the two per-camera paths.
        val outputFile = File(dir, "VID_${timestamp}_composite.mp4")
        compositeOutputPath = outputFile.absolutePath
        primaryOutputPath = null
        secondaryOutputPath = null

        val mainIsPrimary = composite.frontIsMain != true
        val mainCameraId =
            if (mainIsPrimary) primaryCameraId else secondaryCameraId
        val mainRes =
            if (mainIsPrimary) primaryResolution else secondaryResolution
        val insetRes =
            if (mainIsPrimary) secondaryResolution else primaryResolution
        // Relative sensor rotation composes the inset upright against the
        // main camera (back/front sensors typically differ by 180°).
        val relativeRotation = (
            (
                sensorOrientation(
                    if (mainIsPrimary) secondaryCameraId else primaryCameraId,
                ) - sensorOrientation(mainCameraId)
                ).toInt() % 360 + 360
            ) % 360

        try {
            val pipeline = CompositeRecordingPipeline(
                outputPath = outputFile.absolutePath,
                canvasWidth = mainRes.width,
                canvasHeight = mainRes.height,
                mainCameraWidth = mainRes.width,
                mainCameraHeight = mainRes.height,
                insetCameraWidth = insetRes.width,
                insetCameraHeight = insetRes.height,
                bitrate = videoBitrate
                    ?.coerceIn(MIN_VIDEO_BITRATE, Int.MAX_VALUE.toLong())
                    ?.toInt()
                    ?: DEFAULT_VIDEO_BITRATE,
                videoCodec = videoCodec,
                orientationHintDegrees = captureOrientationDegrees(mainCameraId),
                timelapseSpeed = timelapseSpeed?.takeIf { it > 1.0 },
                layout = composite.layout,
                pipPosition = composite.pipPosition ?: "bottomRight",
                pipFraction = (composite.pipFraction ?: 0.3)
                    .toFloat().coerceIn(0.15f, 0.5f),
                insetRelativeRotationDegrees = relativeRotation,
                frameRate = recordingFpsFor(mainCameraId).toInt(),
            )
            compositePipeline = pipeline
            compositePrimarySurface =
                if (mainIsPrimary) pipeline.primarySurface
                else pipeline.secondarySurface
            compositeSecondarySurface =
                if (mainIsPrimary) pipeline.secondarySurface
                else pipeline.primarySurface
            createRecordingSession(primaryDev, compositePrimarySurface!!, true)
            createRecordingSession(
                secondaryDev, compositeSecondarySurface!!, false,
            )
            maxDurationMs?.let { scheduleRecordingAutoStop(it) }
        } catch (e: Exception) {
            recordingStartPending = false
            recordingStartAborted = false
            compositePipeline?.abandonAndRelease()
            compositePipeline = null
            compositePrimarySurface = null
            compositeSecondarySurface = null
            compositeOutputPath?.let { File(it).delete() }
            compositeOutputPath = null
            sessionManager.sendError(
                "recording_error",
                "Failed to start composite recording: ${e.message}",
            )
            sessionManager.onRecordingEnded()
        }
    }

    private fun maybeStartRecorders() {
        if (recordingStartAborted) {
            // stopRecording arrived while the sessions were configuring:
            // never start the recorders. Checked before the ready gates so
            // the teardown runs on the first onConfigured after the abort
            // even if the other session never configures.
            recordingStartPending = false
            recordingStartAborted = false
            cancelRecordingStart()
            return
        }
        if (!primaryRecordingSessionReady || !secondaryRecordingSessionReady) return
        if (isRecording) return
        if (compositePipeline != null) {
            // The pipeline's encoder is already live; frames only started
            // flowing when the recording sessions configured, so the file
            // begins here for practical purposes.
            isRecording = true
            recordingStartPending = false
            sessionManager.sendStateChanged("recording")
            return
        }
        val primary = primaryRecorder ?: return
        val secondary = secondaryRecorder ?: return
        try {
            primary.start()
            secondary.start()
            isRecording = true
            recordingStartPending = false
            sessionManager.sendStateChanged("recording")
        } catch (e: Exception) {
            abortRecordingStart("recording_error", "Failed to start recorders: ${e.message}")
        }
    }

    /**
     * Quiet teardown of a recording start that was aborted by a stop
     * before the sessions finished configuring: releases the prepared
     * (never-started) recorders, deletes the empty output files, and
     * restores both previews. No error event — the caller asked for the
     * stop, so this is the requested outcome, not a failure.
     */
    private fun cancelRecordingStart() {
        cancelRecordingAutoStop()
        primaryRecordingSessionReady = false
        secondaryRecordingSessionReady = false
        stopRecorder(primaryRecorder)
        stopRecorder(secondaryRecorder)
        primaryRecorder = null
        secondaryRecorder = null
        compositePipeline?.abandonAndRelease()
        compositePipeline = null
        compositePrimarySurface = null
        compositeSecondarySurface = null
        compositeOutputPath?.let { File(it).delete() }
        compositeOutputPath = null
        primaryOutputPath?.let { File(it).delete() }
        secondaryOutputPath?.let { File(it).delete() }
        primaryOutputPath = null
        secondaryOutputPath = null
        sessionManager.onRecordingEnded()
        primaryDevice?.let { createPreviewSession(it, true) }
        secondaryDevice?.let { createPreviewSession(it, false) }
    }

    /**
     * Failure cleanup for a recording start that cannot complete: releases
     * both recorders (stopRecorder tolerates a never-started one), clears
     * the gating flags and output paths so stopRecording cannot report
     * phantom files, sends the error event, and rebuilds both previews so
     * the app is not left with a dead preview.
     */
    private fun abortRecordingStart(code: String, message: String, cameraId: String? = null) {
        sessionManager.sendError(code, message, cameraId)
        recordingStartPending = false
        recordingStartAborted = false
        primaryRecordingSessionReady = false
        secondaryRecordingSessionReady = false
        stopRecorder(primaryRecorder)
        stopRecorder(secondaryRecorder)
        primaryRecorder = null
        secondaryRecorder = null
        compositePipeline?.abandonAndRelease()
        compositePipeline = null
        compositePrimarySurface = null
        compositeSecondarySurface = null
        compositeOutputPath = null
        isRecording = false
        primaryOutputPath = null
        secondaryOutputPath = null
        sessionManager.onRecordingEnded()
        primaryDevice?.let { createPreviewSession(it, true) }
        secondaryDevice?.let { createPreviewSession(it, false) }
    }

    /**
     * Stops, resets, and releases [recorder]. Returns true only when stop()
     * succeeded — i.e. the recorder was started and wrote data. A false
     * return means the output file is junk (stop() throws when nothing was
     * recorded, e.g. the start was gated off or the camera died at once)
     * and callers must not announce it via VideoFileReady.
     */
    private fun stopRecorder(recorder: MediaRecorder?): Boolean {
        if (recorder == null) return false
        return try {
            recorder.stop()
            true
        } catch (_: Exception) {
            false
        } finally {
            recorder.reset()
            recorder.release()
        }
    }

    companion object {
        /** Smooth-zoom step cadence (F1.2), ~30 request updates/sec. */
        private const val ZOOM_RAMP_STEP_MS = 33L

        /**
         * Preset ladder used when [validateSessionConfiguration] steps a
         * dual stream's resolution down (largest first; mirrors
         * [CameraSessionManager.resolutionFromPreset]).
         */
        private val RESOLUTION_LADDER = listOf(
            Size(3840, 2160),
            Size(1920, 1080),
            Size(1280, 720),
            Size(640, 480),
        )

        /** One ladder step below [current] (by area), or null at the bottom. */
        private fun stepDownResolution(current: Size): Size? {
            val area = current.width.toLong() * current.height
            return RESOLUTION_LADDER.firstOrNull { it.width.toLong() * it.height < area }
        }

        /**
         * Default per-camera video encoding bitrate when none is configured
         * (bits/sec) — lower than single mode since two encoders run at once.
         */
        // Encoder frame rate when a camera was initialized without an
        // explicit fps (F3.2).
        private const val DEFAULT_RECORDING_FPS = 30

        private const val DEFAULT_VIDEO_BITRATE = 6_000_000

        /** Floor for configured video bitrates (bits/sec). */
        private const val MIN_VIDEO_BITRATE = 100_000L

        /** How long a still capture may stay pending before the watchdog fails it. */
        private const val PHOTO_CAPTURE_TIMEOUT_MS = 5_000L

        /**
         * How long the dual open may take before it is reported as failed —
         * the async replacement for the old CountDownLatch.await(5s).
         */
        private const val OPEN_TIMEOUT_MS = 5_000L
    }
}
