package ni.devotion.duet_media

import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.params.MeteringRectangle
import android.os.Handler

/**
 * The live controls of one camera: torch, zoom, focus and exposure.
 *
 * Each call stores its value in [state] and sends the repeating request again.
 * Without a running session the value is only stored, and the next session
 * picks it up, because every session applies [state] to its requests.
 *
 * Confined to the thread of [handler].
 *
 * @param session the capture session that runs now, or null
 * @param frameCallback receives the results of the repeating request
 * @param newState creates the state on first use, because it asks the camera
 *   service
 */
internal class CameraControls(
    private val cameraId: String,
    private val handler: Handler,
    private val displayRotation: () -> Int,
    private val session: () -> CameraCaptureSession?,
    private val frameCallback: CameraCaptureSession.CaptureCallback?,
    newState: () -> CameraControlState,
) {
    val state: CameraControlState by lazy(LazyThreadSafetyMode.NONE, newState)

    private var builder: CaptureRequest.Builder? = null

    /** Raised by every zoom call, so the steps of an older ramp stop. */
    private var zoomGeneration = 0

    /** Applies [state] to [request] and repeats it on [target] from now on. */
    fun repeat(target: CameraCaptureSession, request: CaptureRequest.Builder) {
        state.applyTo(request)
        builder = request
        target.setRepeatingRequest(request.build(), frameCallback, handler)
    }

    /** Forgets the repeating request, once its session is gone. */
    fun forgetRequest() {
        builder = null
    }

    /** Sends the repeating request again with the current [state]. */
    fun refresh(): Result<Unit> {
        val target = session() ?: return Result.success(Unit)
        val request = builder ?: return Result.success(Unit)
        return runCatching { repeat(target, request) }
    }

    fun setTorch(enabled: Boolean): Result<Unit> {
        if (!state.hasFlashUnit) {
            return failure("torch_unavailable", "Camera $cameraId has no flash unit")
        }
        state.torchEnabled = enabled
        return refresh()
    }

    /** Zooms at once, or over [rampDurationMs] when that is positive. */
    fun setZoom(zoom: Double, rampDurationMs: Long?): Result<Unit> {
        val generation = ++zoomGeneration
        if (rampDurationMs == null || rampDurationMs <= 0) {
            state.setZoom(zoom)
            return refresh()
        }
        val steps = zoomRamp(state.currentZoom.toDouble(), zoom, rampDurationMs)
        stepZoom(steps.iterator(), generation)
        return Result.success(Unit)
    }

    private fun stepZoom(steps: Iterator<Double>, generation: Int) {
        if (generation != zoomGeneration || !steps.hasNext()) return
        state.setZoom(steps.next())
        refresh()
        if (steps.hasNext()) {
            handler.postDelayed({ stepZoom(steps, generation) }, ZOOM_STEP_MS)
        }
    }

    fun setExposureOffset(offset: Double): Result<Unit> {
        state.setExposureOffset(offset)
        return refresh()
    }

    fun setFocusMode(mode: String): Result<Unit> {
        state.afLocked = mode == LOCKED
        return refresh()
    }

    fun setExposureMode(mode: String): Result<Unit> {
        state.aeLocked = mode == LOCKED
        return refresh()
    }

    /** Focuses on a point of the upright preview, or everywhere on null. */
    fun setFocusPoint(x: Double?, y: Double?): Result<Unit> {
        if (x == null || y == null) {
            state.afRegions = null
            return refresh()
        }
        val region = regionAt(x, y) ?: return noRegions("focus_unsupported")
        state.afRegions = arrayOf(region)
        return refresh().onSuccess { scanFocus() }
    }

    /** Measures light at a point of the upright preview, or everywhere on null. */
    fun setExposurePoint(x: Double?, y: Double?): Result<Unit> {
        if (x == null || y == null) {
            state.aeRegions = null
            return refresh()
        }
        val region = regionAt(x, y) ?: return noRegions("exposure_unsupported")
        state.aeRegions = arrayOf(region)
        return refresh()
    }

    private fun regionAt(x: Double, y: Double): MeteringRectangle? =
        state.meteringRectangle(x, y, displayRotation())

    private fun noRegions(code: String): Result<Unit> =
        failure(code, "Camera $cameraId reports no active array size")

    /**
     * Starts one focus scan. The trigger goes back to idle at once, so later
     * repeating requests never start another one. A scan that fails only delays
     * the focus: the region is already applied.
     */
    private fun scanFocus() {
        val target = session() ?: return
        val request = builder ?: return
        val trigger = CaptureRequest.CONTROL_AF_TRIGGER
        try {
            request.set(trigger, CameraMetadata.CONTROL_AF_TRIGGER_START)
            target.capture(request.build(), null, handler)
        } catch (_: Exception) {
            return
        } finally {
            request.set(trigger, CameraMetadata.CONTROL_AF_TRIGGER_IDLE)
        }
    }

    private fun failure(code: String, message: String): Result<Unit> =
        Result.failure(FlutterError(code, message))

    private companion object {
        const val LOCKED = "locked"
    }
}

/** Time between two zoom steps, about 30 request updates a second. */
internal const val ZOOM_STEP_MS = 33L

private const val MAX_ZOOM_STEPS = 120L

/** The zoom values of a ramp, one per [ZOOM_STEP_MS], that ends on [to]. */
internal fun zoomRamp(from: Double, to: Double, durationMs: Long): List<Double> {
    val steps = (durationMs / ZOOM_STEP_MS).coerceIn(1L, MAX_ZOOM_STEPS).toInt()
    return (1..steps).map { from + (to - from) * (it / steps.toDouble()) }
}
