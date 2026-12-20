package ni.devotion.duet_media

import android.util.Log
import io.flutter.view.TextureRegistry

/**
 * Releases a Flutter texture resource that may outlive its engine.
 *
 * `SurfaceProducer.release` closes its image readers and then unregisters
 * the texture through FlutterJNI, which throws RuntimeException "FlutterJNI
 * is not attached to native" once the engine has detached (an activity
 * closed while capturing, or a relaunch with CLEAR_TASK after a reinstall).
 * The readers are already closed by then and the native texture dies with
 * the engine, so after detach that exception is dropped instead of killing
 * the app. While the engine is attached every exception still propagates.
 */
internal object EngineSafeRelease {
    private const val TAG = "DuetMedia"

    /**
     * Runs [release]. Returns false when it threw after the engine had
     * detached ([engineAttached] false) and the exception was dropped.
     */
    fun run(engineAttached: Boolean, release: () -> Unit): Boolean {
        try {
            release()
            return true
        } catch (error: RuntimeException) {
            if (engineAttached) throw error
            logDropped(error)
            return false
        }
    }

    /**
     * Releases [producer] through [run], also when its surface was never used.
     *
     * Below API 29, and on Huawei up to API 29, Flutter backs the producer
     * with a SurfaceTexture. Its `release` uses the surface without checking
     * that `getSurface` ever made one, and throws NullPointerException when
     * the preview was off or the camera closed before its first session. So
     * the surface is made first. `handlesCropAndRotation` is true for exactly
     * that producer; the ImageReader one needs no surface and gets none.
     */
    fun releaseProducer(
        engineAttached: Boolean,
        producer: TextureRegistry.SurfaceProducer,
    ): Boolean = run(engineAttached) {
        if (producer.handlesCropAndRotation()) producer.getSurface()
        producer.release()
    }

    private fun logDropped(error: RuntimeException) {
        try {
            Log.w(TAG, "texture release after engine detach: ${error.message}")
        } catch (_: RuntimeException) {
            return
        }
    }
}
