package ni.devotion.duet_media

import android.graphics.Rect
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.params.MeteringRectangle
import android.os.Build
import android.util.Range

/**
 * Per-camera capture-control state: torch, zoom, and focus/exposure metering
 * regions.
 *
 * Owned by the session's camera (or primary) handler thread — the same
 * confinement as every other mutable session field. Control setters mutate
 * the fields here; [applyTo] is the ONE place this state is turned into
 * [CaptureRequest] keys. Every repeating-request (re)build — preview start,
 * recording start/stop, analysis-surface add/remove, and live control
 * refreshes — calls [applyTo] on its builder, so a control set once survives
 * every session rebuild and the individual controls always compose (changing
 * the zoom never drops the torch, etc.).
 */
/**
 * Applies a one-shot photo flash (F1.4) to a still-capture [builder]:
 * 'auto' -> CONTROL_AE_MODE_ON_AUTO_FLASH, 'always' ->
 * CONTROL_AE_MODE_ON_ALWAYS_FLASH; anything else leaves the request as
 * [CameraControlState.applyTo] configured it (flash off / torch state).
 * Best-effort single-request flash — no AE precapture sequence is run, so
 * exposure convergence matches what the HAL does for a plain flash still.
 * No-op on cameras without a flash unit, and while the torch is on the
 * torch wins (the still is lit continuously anyway).
 */
internal fun applyOneShotFlash(
    builder: CaptureRequest.Builder,
    flashMode: String?,
    controls: CameraControlState,
) {
    if (!controls.hasFlashUnit || controls.torchEnabled) return
    when (flashMode) {
        "auto" -> builder.set(
            CaptureRequest.CONTROL_AE_MODE,
            CaptureRequest.CONTROL_AE_MODE_ON_AUTO_FLASH,
        )
        "always" -> builder.set(
            CaptureRequest.CONTROL_AE_MODE,
            CaptureRequest.CONTROL_AE_MODE_ON_ALWAYS_FLASH,
        )
    }
}

internal class CameraControlState(
    private val characteristics: CameraCharacteristics,
) {

    /** Whether this camera has a flash unit (torch-capable). */
    val hasFlashUnit: Boolean =
        characteristics.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true

    /** Torch on/off; applied as FLASH_MODE_TORCH/OFF on the repeating request. */
    var torchEnabled: Boolean = false

    /** Effective zoom ratio (1.0 = none), already clamped by [setZoom]. */
    private var zoomRatio: Float = 1.0f

    /**
     * Tap-to-focus metering regions; null = continuous auto-focus with no
     * explicit region (the reset state).
     */
    var afRegions: Array<MeteringRectangle>? = null

    /** Exposure metering regions; null = default metering (the reset state). */
    var aeRegions: Array<MeteringRectangle>? = null

    /** AE compensation in device-specific steps, clamped by [setExposureOffset]. */
    private var aeCompensationSteps: Int = 0

    /**
     * Focus lock (F1.3): switching the repeating request from the
     * continuous AF mode to AF_MODE_AUTO without firing a trigger freezes
     * the lens at its current position; releasing restores the normal
     * region/continuous logic.
     */
    var afLocked: Boolean = false

    /** AE lock (F1.3): freezes exposure at its current values. */
    var aeLocked: Boolean = false

    /**
     * Video stabilization request from the init config (F1.6): "off"
     * disables, anything else enables when the device supports it
     * (Android has no cinematic tier). Null keeps the template default.
     */
    var stabilization: String? = null

    /** AE target fps range picked by [setTargetFps]; null = untouched. */
    private var targetFpsRange: Range<Int>? = null

    /** The zoom ratio currently applied (for ramp interpolation). */
    val currentZoom: Float
        get() = zoomRatio

    /**
     * Clamps [zoom] to the camera's supported range and stores it. On API
     * 30+ the range is CONTROL_ZOOM_RATIO_RANGE; below that (or when the
     * device does not report a ratio range) it is
     * [1, SCALER_AVAILABLE_MAX_DIGITAL_ZOOM]. Returns the effective ratio.
     */
    fun setZoom(zoom: Double): Float {
        val requested = zoom.toFloat()
        val range = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            characteristics.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)
        } else {
            null
        }
        zoomRatio = if (range != null) {
            requested.coerceIn(range.lower, range.upper)
        } else {
            val maxDigital = characteristics
                .get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 1f
            requested.coerceIn(1f, maxDigital.coerceAtLeast(1f))
        }
        return zoomRatio
    }

    /**
     * Picks the AE target fps range for [fps] (F1.5): the tightest
     * supported range containing it, preferring the fixed [fps, fps]
     * range so the sensor holds cadence instead of dipping in low light.
     * No containing range leaves the template default untouched.
     */
    fun setTargetFps(fps: Int) {
        val available = characteristics.get(
            CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES,
        ) ?: return
        targetFpsRange = available
            .filter { it.contains(fps) }
            .minByOrNull { (it.upper - it.lower) * 1000 + (it.upper - fps) }
    }

    /**
     * Clamps [offsetEv] (EV stops) to CONTROL_AE_COMPENSATION_RANGE,
     * quantized to CONTROL_AE_COMPENSATION_STEP, and stores it. Returns
     * the EV actually applied (0.0 when the camera has no compensation).
     */
    fun setExposureOffset(offsetEv: Double): Double {
        val range = characteristics
            .get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE)
        val step = characteristics
            .get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP)
        val stepEv = step?.toDouble() ?: 0.0
        if (range == null || stepEv <= 0.0) {
            aeCompensationSteps = 0
            return 0.0
        }
        val steps = Math.round(offsetEv / stepEv).toInt()
            .coerceIn(range.lower, range.upper)
        aeCompensationSteps = steps
        return steps * stepEv
    }

    /**
     * Applies the whole stored control state to [builder]. Every key this
     * class manages is set unconditionally (regions cleared with a weight-0
     * rectangle), so the same long-lived builder can be re-applied after any
     * state change without stale keys lingering.
     */
    fun applyTo(builder: CaptureRequest.Builder) {
        // Torch. FLASH_MODE only takes effect while CONTROL_AE_MODE is ON
        // (not one of the ON_*_FLASH modes), so pin it explicitly.
        if (hasFlashUnit) {
            builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
            builder.set(
                CaptureRequest.FLASH_MODE,
                if (torchEnabled) {
                    CaptureRequest.FLASH_MODE_TORCH
                } else {
                    CaptureRequest.FLASH_MODE_OFF
                },
            )
        }

        // Zoom: CONTROL_ZOOM_RATIO on API 30+, SCALER_CROP_REGION math below
        // (or when the device reports no ratio range).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            characteristics.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE) != null
        ) {
            builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, zoomRatio)
        } else {
            cropRegionFor(zoomRatio)?.let {
                builder.set(CaptureRequest.SCALER_CROP_REGION, it)
            }
        }

        // Focus: explicit regions switch to AF_MODE_AUTO (the one-shot
        // trigger is fired separately by the owning session); no regions
        // keeps the continuous mode this plugin's repeating requests have
        // always used (CONTINUOUS_VIDEO — the session is video-centric, so
        // it doubles as the "reset to continuous" state).
        val maxAf = characteristics.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
        val af = afRegions
        if (afLocked) {
            // Locked: AUTO with no trigger holds the lens where it is,
            // whatever regions were active when the lock landed.
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_AUTO)
        } else if (af != null && maxAf > 0) {
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_AUTO)
            builder.set(CaptureRequest.CONTROL_AF_REGIONS, af)
        } else {
            builder.set(
                CaptureRequest.CONTROL_AF_MODE,
                CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO,
            )
            if (maxAf > 0) builder.set(CaptureRequest.CONTROL_AF_REGIONS, NO_REGIONS)
        }

        // Exposure metering regions (null clears back to default metering).
        val maxAe = characteristics.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0
        if (maxAe > 0) {
            builder.set(CaptureRequest.CONTROL_AE_REGIONS, aeRegions ?: NO_REGIONS)
        }

        // Exposure compensation (F1.1); 0 is the neutral default.
        builder.set(
            CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION,
            aeCompensationSteps,
        )

        // AE lock (F1.3); false is the neutral default.
        builder.set(CaptureRequest.CONTROL_AE_LOCK, aeLocked)

        // Target fps range (F1.5), when the config's fps mapped onto a
        // supported range.
        targetFpsRange?.let {
            builder.set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, it)
        }

        // Video stabilization (F1.6). Only set when requested AND the
        // device advertises the ON mode; otherwise the template default
        // stands (matching the pre-F1.6 behavior).
        val stab = stabilization
        if (stab != null) {
            val modes = characteristics.get(
                CameraCharacteristics.CONTROL_AVAILABLE_VIDEO_STABILIZATION_MODES,
            ) ?: IntArray(0)
            val on = CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE_ON
            val off = CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE_OFF
            when {
                stab == "off" -> builder.set(
                    CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE, off,
                )
                modes.contains(on) -> builder.set(
                    CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE, on,
                )
            }
        }
    }

    /**
     * Center-crop rectangle implementing [zoom] on pre-ratio devices: the
     * active array shrunk by 1/zoom on each axis and centered, in the
     * SCALER_CROP_REGION coordinate system ((0,0) = top-left of the active
     * array). Null when the device reports no active array size.
     */
    private fun cropRegionFor(zoom: Float): Rect? {
        val active = characteristics
            .get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE) ?: return null
        val z = zoom.coerceAtLeast(1f)
        val cropW = (active.width() / z).toInt().coerceAtLeast(1)
        val cropH = (active.height() / z).toInt().coerceAtLeast(1)
        val dx = (active.width() - cropW) / 2
        val dy = (active.height() - cropH) / 2
        return Rect(dx, dy, dx + cropW, dy + cropH)
    }

    /**
     * Converts a normalized upright-preview point (0.0–1.0, x right, y down,
     * relative to what the user sees upright) into a sensor-active-array
     * [MeteringRectangle], or null when the device reports no active array.
     *
     * Rotation math: the upright preview is the sensor frame rotated
     * clockwise by
     *
     *   rot = (sensorOrientation - displayRotation + 360) % 360   (back)
     *   rot = (sensorOrientation + displayRotation) % 360         (front)
     *
     * and, for the front camera, mirrored horizontally for display (matching
     * the orientation contract documented on
     * [DuetMediaFlutterApi.onDeviceOrientationChanged]). To map a display
     * point back into sensor space the transform is inverted in reverse
     * order: un-mirror first (x → 1 − x, front only), then undo the
     * rotation. A clockwise image rotation by rot sends sensor point
     * (xs, ys) to display point (xd, yd):
     *
     *   rot 0:   (xd, yd) = (xs, ys)
     *   rot 90:  (xd, yd) = (1 − ys, xs)
     *   rot 180: (xd, yd) = (1 − xs, 1 − ys)
     *   rot 270: (xd, yd) = (ys, 1 − xs)
     *
     * so the inverse applied here is
     *
     *   rot 0:   xs = xd       ys = yd
     *   rot 90:  xs = yd       ys = 1 − xd
     *   rot 180: xs = 1 − xd   ys = 1 − yd
     *   rot 270: xs = 1 − yd   ys = xd
     *
     * The sensor-normalized point is scaled into
     * SENSOR_INFO_ACTIVE_ARRAY_SIZE ((0,0) = top-left of the active array,
     * the AF/AE region coordinate system) and a region of
     * [METERING_REGION_FRACTION] of the array size is centered on it,
     * clamped to the array bounds.
     */
    fun meteringRectangle(
        x: Double,
        y: Double,
        displayRotationDegrees: Int,
    ): MeteringRectangle? {
        val active = characteristics
            .get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE) ?: return null
        val sensorOrientation =
            characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
        val front = characteristics.get(CameraCharacteristics.LENS_FACING) ==
            CameraCharacteristics.LENS_FACING_FRONT

        val rot = if (front) {
            (sensorOrientation + displayRotationDegrees) % 360
        } else {
            (sensorOrientation - displayRotationDegrees + 360) % 360
        }

        var xd = x.coerceIn(0.0, 1.0)
        val yd = y.coerceIn(0.0, 1.0)
        if (front) xd = 1.0 - xd // un-mirror the front preview first

        val (xs, ys) = when (rot) {
            90 -> yd to (1.0 - xd)
            180 -> (1.0 - xd) to (1.0 - yd)
            270 -> (1.0 - yd) to xd
            else -> xd to yd
        }

        val width = active.width()
        val height = active.height()
        val halfW = ((width * METERING_REGION_FRACTION) / 2).toInt().coerceAtLeast(1)
        val halfH = ((height * METERING_REGION_FRACTION) / 2).toInt().coerceAtLeast(1)
        val cx = (xs * width).toInt()
        val cy = (ys * height).toInt()
        val left = (cx - halfW).coerceIn(0, width - 1)
        val top = (cy - halfH).coerceIn(0, height - 1)
        val right = (cx + halfW).coerceIn(left + 1, width)
        val bottom = (cy + halfH).coerceIn(top + 1, height)
        return MeteringRectangle(
            left, top, right - left, bottom - top,
            MeteringRectangle.METERING_WEIGHT_MAX,
        )
    }

    companion object {
        /** Metering region edge as a fraction of the active array size. */
        private const val METERING_REGION_FRACTION = 0.1

        /**
         * "No region" marker: a single zero-area, weight-0
         * (METERING_WEIGHT_DONT_CARE) rectangle. Setting this is the safe
         * way to clear a region key on a long-lived builder.
         */
        private val NO_REGIONS = arrayOf(MeteringRectangle(0, 0, 0, 0, 0))
    }
}
