package ni.devotion.duet_media

import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.SessionConfiguration
import android.os.Build
import android.util.Size
import android.view.Surface
import androidx.annotation.RequiresApi

/**
 * Makes the outputs of a camera small enough to run next to another camera.
 *
 * Two cameras share the bandwidth of the device, so a session that works alone
 * can be refused. The photo output goes first, and then the resolution goes
 * down step by step. The app hears about each step as
 * `dual_configuration_downgraded`.
 */
@RequiresApi(Build.VERSION_CODES.R)
internal class DualStreamBudget(private val events: CameraSessionManager) {

    /** Reduces [unit] until it can run with [recorder], or cannot get smaller. */
    fun fit(unit: CameraUnit, recorder: Surface?) {
        if (isSupported(unit, recorder)) return
        if (unit.photoReader != null) {
            unit.closePhotoReader()
            report(unit, "photo capture disabled for this session")
            if (isSupported(unit, recorder)) return
        }
        while (true) {
            val smaller = nextSmaller(unit.resolution) ?: return
            unit.resize(smaller)
            events.sendPreviewSize(smaller, unit.cameraId)
            report(unit, "resolution stepped down to ${smaller.width}x${smaller.height}")
            if (isSupported(unit, recorder)) return
        }
    }

    /** A device that cannot answer counts as a yes: trying is the only way. */
    private fun isSupported(unit: CameraUnit, recorder: Surface?): Boolean {
        val device = unit.device ?: return true
        val outputs = unit.outputs(recorder)
        if (outputs.isEmpty()) return true
        val configuration = SessionConfiguration(
            SessionConfiguration.SESSION_REGULAR,
            outputs.map(::OutputConfiguration),
            { it.run() },
            NoCallback,
        )
        return try {
            device.isSessionConfigurationSupported(configuration)
        } catch (_: Exception) {
            true
        }
    }

    private fun report(unit: CameraUnit, change: String) = events.sendError(
        "dual_configuration_downgraded",
        "Camera ${unit.cameraId} exceeds the concurrent-camera stream budget: $change",
        unit.cameraId,
    )

    private object NoCallback : CameraCaptureSession.StateCallback() {
        override fun onConfigured(session: CameraCaptureSession) = Unit
        override fun onConfigureFailed(session: CameraCaptureSession) = Unit
    }
}

private val LADDER = listOf(3840 to 2160, 1920 to 1080, 1280 to 720, 640 to 480)

/** The next size below [current] that every camera has, or null. */
internal fun nextSmaller(current: PixelSize): PixelSize? =
    LADDER.map { (width, height) -> PixelSize(width, height) }
        .firstOrNull { it.area < current.area }

private fun nextSmaller(current: Size): Size? =
    nextSmaller(PixelSize(current.width, current.height))?.let { Size(it.width, it.height) }
