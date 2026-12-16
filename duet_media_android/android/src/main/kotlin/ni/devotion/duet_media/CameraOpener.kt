package ni.devotion.duet_media

import android.annotation.SuppressLint
import android.content.Context
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.os.Handler

/**
 * Opens cameras and counts the ones that have not answered yet.
 *
 * Opening takes time, and the camera can arrive after the session was released.
 * A device that is delivered to a thread that is gone is never closed, and
 * keeps the camera busy for everyone, so a session waits for [unsettled] to
 * reach zero before it stops its thread.
 *
 * @param onSettled called after each first answer of a camera
 */
internal class CameraOpener(
    private val context: Context,
    private val handler: Handler,
    private val onSettled: () -> Unit,
) {
    /** What became of an open. Both can be called again later on. */
    interface Result {
        fun onOpened(device: CameraDevice)

        /** The camera went away, at once or later; see [CameraLossReason]. */
        fun onLost(device: CameraDevice, reason: String, detail: String)
    }

    var unsettled = 0
        private set

    /** Opens [cameraId]. Throws when the camera service refuses at once. */
    @SuppressLint("MissingPermission")
    fun open(cameraId: String, result: Result) {
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val callback = Callback(result)
        unsettled++
        try {
            manager.openCamera(cameraId, callback, handler)
        } catch (e: Exception) {
            callback.settle()
            throw e
        }
    }

    private inner class Callback(private val result: Result) : CameraDevice.StateCallback() {
        private var settled = false

        fun settle() {
            if (settled) return
            settled = true
            unsettled--
            onSettled()
        }

        override fun onOpened(camera: CameraDevice) {
            settle()
            result.onOpened(camera)
        }

        override fun onDisconnected(camera: CameraDevice) {
            settle()
            val reason = CameraLossReason.DISCONNECTED
            result.onLost(camera, reason, "disconnected: ${CameraLossReason.describe(reason)}")
        }

        override fun onError(camera: CameraDevice, error: Int) {
            settle()
            val reason = CameraLossReason.fromStateError(error)
            result.onLost(camera, reason, "error: $error, ${CameraLossReason.describe(reason)}")
        }
    }
}
