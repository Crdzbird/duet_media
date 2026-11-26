package ni.devotion.duet_media

import android.hardware.camera2.CameraManager
import android.os.Handler

/**
 * Tells Dart when a camera lost to another client can be reopened: face
 * unlock, for example, opens the front camera on every wake and evicts
 * the app until it closes it again.
 *
 * Registers a [CameraManager.AvailabilityCallback] only while a camera is
 * watched. Registration replays the status of every camera through
 * [handler]; the readiness check runs from a runnable posted to the same
 * handler right after registering, so it sees the whole replay and not a
 * partial one. Main-thread confined: [handler] must be the main handler.
 */
internal class CameraAvailabilityWatcher(
    private val cameraManager: CameraManager?,
    private val handler: Handler,
    private val onAvailable: (String) -> Unit,
) {
    private val watchList = CameraWatchList()
    private var registered = false
    private var primed = false
    private var registration = 0

    private val callback = object : CameraManager.AvailabilityCallback() {
        override fun onCameraAvailable(cameraId: String) {
            watchList.markAvailable(cameraId)
            if (primed) deliver()
        }

        override fun onCameraUnavailable(cameraId: String) {
            watchList.markUnavailable(cameraId)
        }
    }

    /** Watches [cameraId] until it can be reopened. */
    fun watch(cameraId: String) {
        if (!watchList.arm(cameraId)) return
        unregister()
        register()
    }

    /** Stops watching every camera. */
    fun stop() {
        watchList.clear()
        unregister()
    }

    private fun register() {
        val manager = cameraManager ?: return
        try {
            manager.registerAvailabilityCallback(callback, handler)
        } catch (_: RuntimeException) {
            watchList.clear()
            return
        }
        registered = true
        val current = ++registration
        handler.post {
            if (registered && current == registration) {
                primed = true
                deliver()
            }
        }
    }

    private fun deliver() {
        watchList.takeReady().forEach(onAvailable)
        if (watchList.isEmpty) unregister()
    }

    private fun unregister() {
        if (!registered) return
        registered = false
        primed = false
        watchList.resetAvailability()
        cameraManager?.unregisterAvailabilityCallback(callback)
    }
}
