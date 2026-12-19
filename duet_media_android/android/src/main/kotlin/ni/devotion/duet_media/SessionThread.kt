package ni.devotion.duet_media

import android.os.Handler
import android.os.HandlerThread
import android.os.Looper

/**
 * The thread that owns a session. All of its state changes there, so checks and
 * changes cannot race, and camera callbacks need no locks.
 *
 * @param onError receives the message of an exception that posted work threw
 */
internal class SessionThread(
    name: String,
    private val onError: (String) -> Unit,
) {
    private val thread = HandlerThread(name).apply { start() }
    val handler = Handler(thread.looper)

    /**
     * Runs [block] at once when already on this thread, so work that a timer or
     * a camera callback starts keeps its order, and posts it otherwise. False
     * when the thread has quit and [block] never runs.
     */
    fun run(block: () -> Unit): Boolean {
        if (Looper.myLooper() == handler.looper) {
            block()
            return true
        }
        return handler.post {
            try {
                block()
            } catch (e: Exception) {
                onError(e.message ?: "Unknown error")
            }
        }
    }

    /**
     * Runs [block], which reports through [onResult] exactly once. An exception
     * in it, or a thread that has quit, is reported there too.
     */
    fun <T> runFor(onResult: (Result<T>) -> Unit, block: () -> Unit) {
        val posted = run {
            try {
                block()
            } catch (e: Exception) {
                onResult(Result.failure(e))
            }
        }
        if (!posted) onResult(Result.failure(IllegalStateException("Camera session released")))
    }

    /**
     * Quits after [delayMs]. The camera service delivers its close callbacks
     * late, and one that reaches a thread that is gone is lost.
     */
    fun quitAfter(delayMs: Long) {
        handler.postDelayed({ thread.quitSafely() }, delayMs)
    }
}
