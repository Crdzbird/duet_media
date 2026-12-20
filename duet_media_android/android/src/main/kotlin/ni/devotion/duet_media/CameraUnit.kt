package ni.devotion.duet_media

import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraDevice
import android.media.ImageReader
import android.os.Handler
import android.util.Size
import android.view.Surface
import io.flutter.view.TextureRegistry

/** How one camera of a session is set up. */
internal class CameraSetup(
    val profile: CameraProfile,
    val surfaceProducer: TextureRegistry.SurfaceProducer,
    val resolution: Size,
    val fps: Int?,
    val stabilization: String?,
    /** False keeps the preview black, so the camera only feeds the analysis. */
    val showsPreview: Boolean = true,
)

/**
 * One camera of a session: its device, its capture session, and everything that
 * reads from it. A single session has one, a dual session two.
 *
 * Confined to the thread of [handler], for both cameras of a dual session too.
 *
 * @param frameHandler the thread that reads analysis frames
 * @param frameCallback receives the result of every preview frame, or null
 */
internal class CameraUnit(
    private val setup: CameraSetup,
    private val handler: Handler,
    frameHandler: Handler,
    private val still: StillCapture,
    thermal: ThermalState,
    manager: CameraSessionManager,
    frameCallback: CameraCaptureSession.CaptureCallback?,
    owner: Owner,
) {
    /** The session this camera belongs to. */
    interface Owner {
        val isDual: Boolean

        /** True during a recording, which a smaller reader must not disturb. */
        val keepsReader: Boolean

        /** Makes a new capture session with the outputs [unit] has now. */
        fun rebuild(unit: CameraUnit)
    }

    /** What becomes of a capture session. */
    interface Events {
        /** Asked when the session is ready; false closes it again. */
        fun accepts(): Boolean = true

        fun onRunning()

        fun onFailed(message: String)

        /** A newer session took over, or the camera is gone. */
        fun onStale(cameraGone: Boolean) = Unit
    }

    val profile: CameraProfile = setup.profile
    val cameraId: String get() = profile.cameraId

    /** The size of the preview and the recordings. */
    var resolution: Size = setup.resolution
        private set

    /** The rate to declare in a recording; see [VideoSpec]. */
    val recordingFps: Double = (setup.fps ?: DEFAULT_FPS).toDouble()

    var device: CameraDevice? = null

    var session: CameraCaptureSession? = null
        private set

    /** Null until the camera is open, and when it has no room for photos. */
    var photoReader: ImageReader? = null
        private set

    /** Flutter takes the surface away while the app is in the background. */
    var hasPreviewSurface = true

    /** Raised to make a capture session that is still being made stale. */
    private var generation = 0

    private val giveUpWaiting = Runnable { commands.settled() }

    private val giveUpWrites = Runnable { writes.ended() }

    private val writes: CameraWrites = CameraWrites(
        post = { handler.post(it) },
        arm = { handler.postDelayed(giveUpWrites, WRITES_TIMEOUT_MS) },
        disarm = { handler.removeCallbacks(giveUpWrites) },
    )

    /** What the app asked for while this camera was not ready. */
    val commands: PendingCommands = PendingCommands(
        arm = { handler.postDelayed(giveUpWaiting, SETTLE_TIMEOUT_MS) },
        disarm = { handler.removeCallbacks(giveUpWaiting) },
        onError = { manager.sendError("operation_error", it, cameraId) },
    )

    val controls = CameraControls(
        cameraId = cameraId,
        handler = handler,
        displayRotation = { manager.displayRotationDegrees },
        session = { session },
        frameCallback = frameCallback,
        newState = {
            CameraControlState(profile.characteristics()).also {
                setup.fps?.let(it::setTargetFps)
                it.stabilization = setup.stabilization
            }
        },
    )

    val feed = FrameFeed(
        camera = profile,
        flutterApi = manager.flutterApi,
        ownerHandler = handler,
        frameHandler = frameHandler,
        thermal = thermal,
        displayRotation = { manager.displayRotationDegrees },
        host = object : FrameFeed.Host {
            override val sessionSize get() = PixelSize(resolution.width, resolution.height)
            override val isDual get() = owner.isDual
            override val keepsReader get() = owner.keepsReader
            override val hasDevice get() = device != null
            override fun rebuildSession() = owner.rebuild(this@CameraUnit)
            override fun refreshRequest() {
                controls.refresh()
            }
        },
    )

    /** Creates the photo output, unless there is one. */
    fun openPhotoReader(size: Size) {
        if (photoReader == null) photoReader = still.createReader(cameraId, size)
    }

    fun closePhotoReader() {
        photoReader?.close()
        photoReader = null
    }

    /** Changes the size of the preview and of later recordings. */
    fun resize(size: Size) {
        resolution = size
        setup.surfaceProducer.setSize(size.width, size.height)
    }

    /** The running camera for a photo, or null when it cannot take one now. */
    fun photoSource(): StillCapture.Source? {
        val camera = device ?: return null
        val running = session ?: return null
        val reader = photoReader ?: return null
        return StillCapture.Source(profile, controls, camera, running, reader)
    }

    /** Everything a session writes to, with [recorder] during a recording. */
    fun outputs(recorder: Surface?): List<Surface> =
        listOfNotNull(previewSurface, recorder, feed.surface, photoReader?.surface)

    /**
     * Replaces the capture session with one that shows the preview and, with
     * [recorder], records. Without a surface to show the preview on it only
     * closes the old one; a recording then goes on without a preview.
     */
    fun startSession(recorder: Surface?, events: Events) {
        val camera = device ?: return
        dropSession(dropPending = true)
        val preview = previewSurface
        val streams = listOfNotNull(preview, recorder)
        val analysis = feed.surface
        val lacksPreview = recorder == null && setup.showsPreview && preview == null
        if (lacksPreview || (streams.isEmpty() && analysis == null)) {
            commands.settled()
            return
        }
        commands.settling()
        val mine = generation
        val template = templateFor(recorder)
        camera.createCaptureSession(
            outputs(recorder),
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(configured: CameraCaptureSession) {
                    if (closeIfStale(configured, camera, mine, events)) return
                    if (!events.accepts()) {
                        configured.close()
                        settle(mine)
                        return
                    }
                    session = configured
                    feed.closeRetired()
                    try {
                        val request = camera.createCaptureRequest(template)
                        streams.forEach(request::addTarget)
                        feed.attach(request, analysis, required = streams.isEmpty())
                        controls.repeat(configured, request)
                        writes.began()
                        events.onRunning()
                    } catch (e: Exception) {
                        events.onFailed("Session closed: ${e.message}")
                    }
                    settle(mine)
                }

                override fun onReady(ready: CameraCaptureSession) {
                    if (ready === session) writes.paused()
                }

                override fun onConfigureFailed(failed: CameraCaptureSession) {
                    if (closeIfStale(failed, camera, mine, events)) return
                    events.onFailed("Failed to configure the capture session")
                    settle(mine)
                }
            },
            handler,
        )
    }

    /**
     * Stops the camera writing to its outputs, until the next session starts,
     * and runs [command], which ends [recording]. When the recorder or the
     * camera cannot take late frames, that is after the last one; see
     * [CameraWrites]. What the app asks for in between waits for [commands].
     */
    fun stopFrames(recording: ActiveRecording, command: () -> Unit) {
        commands.opening()
        stopRepeating()
        if (recording.needsQuietCamera || profile.isLegacy) {
            writes.whenEnded(command)
            return
        }
        command()
    }

    private fun stopRepeating() {
        try {
            session?.stopRepeating()
        } catch (_: CameraAccessException) {
            return
        } catch (_: IllegalStateException) {
            return
        }
    }

    /**
     * Closes the capture session.
     *
     * @param dropPending also drops one that is still being made. A recording
     *   that is starting needs its session to report back.
     */
    fun closeSession(dropPending: Boolean = true) {
        dropSession(dropPending)
        if (dropPending) commands.settled()
    }

    private fun dropSession(dropPending: Boolean) {
        if (dropPending) generation++
        session?.close()
        session = null
        writes.ended()
        controls.forgetRequest()
    }

    /**
     * Closes the camera and then all that reads from it, so the camera never
     * writes to a reader that is gone.
     */
    fun close() {
        dropSession(dropPending = true)
        device?.close()
        device = null
        feed.close()
        closePhotoReader()
        commands.settled()
    }

    /** Ends the wait, unless the session [mine] already has a successor. */
    private fun settle(mine: Int) {
        if (mine == generation) commands.settled()
    }

    private val previewSurface: Surface?
        get() = if (setup.showsPreview && hasPreviewSurface) setup.surfaceProducer.surface else null

    private fun templateFor(recorder: Surface?): Int =
        if (recorder == null) CameraDevice.TEMPLATE_PREVIEW else CameraDevice.TEMPLATE_RECORD

    private fun closeIfStale(
        configured: CameraCaptureSession,
        camera: CameraDevice,
        mine: Int,
        events: Events,
    ): Boolean {
        if (mine == generation && device === camera) return false
        configured.close()
        events.onStale(cameraGone = device !== camera)
        return true
    }

    private companion object {
        const val DEFAULT_FPS = 30

        /** Longer than any camera takes, so a command never waits forever. */
        const val SETTLE_TIMEOUT_MS = 5_000L

        /** Longer than the frames on the way take, and short for the app. */
        const val WRITES_TIMEOUT_MS = 500L
    }
}
