package ni.devotion.duet_media

import android.os.Handler
import android.os.SystemClock
import android.util.Log

/**
 * A camera switch that waits for its first frame.
 *
 * The two cameras need a different rotation and mirroring. An answer before the
 * new camera draws would let the app turn the last frame of the old one, which
 * then shows upside down for a moment.
 *
 * Confined to the thread of [handler].
 */
internal class CameraSwitch(private val handler: Handler) {
    private var pending: ((Result<Unit>) -> Unit)? = null
    private var startedMs = 0L
    private val timeout = Runnable { fail("session_error", "Camera switch timed out") }

    val isPending: Boolean get() = pending != null

    /** Answers [onResult] when [complete] or [fail] is called, or in time. */
    fun begin(onResult: (Result<Unit>) -> Unit) {
        pending = onResult
        startedMs = SystemClock.elapsedRealtime()
        handler.postDelayed(timeout, TIMEOUT_MS)
    }

    /** The new camera [cameraId] delivered a frame. */
    fun complete(cameraId: String) {
        val duration = SystemClock.elapsedRealtime() - startedMs
        Log.i("DuetMedia", "switch to $cameraId first-frame latency=${duration}ms")
        answer(Result.success(Unit))
    }

    fun fail(code: String, message: String) =
        answer(Result.failure(FlutterError(code, message)))

    private fun answer(result: Result<Unit>) {
        val onResult = pending ?: return
        pending = null
        handler.removeCallbacks(timeout)
        onResult(result)
    }

    private companion object {
        const val TIMEOUT_MS = 4_000L
    }
}
