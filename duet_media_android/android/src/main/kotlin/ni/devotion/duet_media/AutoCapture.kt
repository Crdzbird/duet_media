package ni.devotion.duet_media

import android.os.Handler

/**
 * Takes a photo again and again: every few milliseconds, or every few frames.
 *
 * Confined to the thread of [handler].
 *
 * @param canTake false while a photo is in flight. A frame count that is
 *   reached then waits, so the photo is taken on the first free frame.
 * @param take takes one photo
 */
internal class AutoCapture(
    private val handler: Handler,
    private val canTake: () -> Boolean,
    private val take: () -> Unit,
) {
    private var timer: Runnable? = null
    private var frameInterval = 0
    private var frames = 0

    fun start(config: ApiAutoCaptureConfig) {
        stop()
        when (config.type) {
            ApiAutoCaptureType.TIMED -> repeatEvery(config.intervalMs ?: DEFAULT_INTERVAL_MS)
            ApiAutoCaptureType.FRAME_INTERVAL ->
                frameInterval = (config.frameCount ?: DEFAULT_FRAMES).toInt().coerceAtLeast(1)
        }
    }

    fun stop() {
        timer?.let(handler::removeCallbacks)
        timer = null
        frameInterval = 0
        frames = 0
    }

    /** Call for every frame of the preview; it costs nothing while stopped. */
    fun onFrame() {
        if (frameInterval == 0) return
        if (frames < frameInterval) frames++
        if (frames < frameInterval || !canTake()) return
        frames = 0
        take()
    }

    private fun repeatEvery(intervalMs: Long) {
        val task = object : Runnable {
            override fun run() {
                take()
                handler.postDelayed(this, intervalMs)
            }
        }
        timer = task
        handler.postDelayed(task, intervalMs)
    }

    private companion object {
        const val DEFAULT_INTERVAL_MS = 3000L
        const val DEFAULT_FRAMES = 30L
    }
}
