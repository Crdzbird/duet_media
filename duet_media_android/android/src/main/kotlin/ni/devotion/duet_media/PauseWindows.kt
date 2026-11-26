package ni.devotion.duet_media

/**
 * The pauses of one recording on the monotonic clock, in microseconds.
 *
 * The microphone can deliver sound well after it was captured (seconds,
 * on a loaded emulator), so a sound buffer is judged by its capture time
 * rather than by when it arrives: [pausedBefore] drops sound captured
 * inside a pause and tells how much paused time lies before the rest,
 * which is the shift that keeps sound and picture together.
 *
 * Written on the camera thread, read on the microphone thread.
 */
internal class PauseWindows {
    private val closed = mutableListOf<Pair<Long, Long>>()
    private var openSinceUs = -1L

    /** Starts a pause at [atUs]; ignored while one is open. */
    @Synchronized
    fun pause(atUs: Long) {
        if (openSinceUs < 0) openSinceUs = atUs
    }

    /** Ends the open pause at [atUs]; ignored when none is open. */
    @Synchronized
    fun resume(atUs: Long) {
        if (openSinceUs < 0) return
        closed.add(openSinceUs to atUs)
        openSinceUs = -1L
    }

    /**
     * Paused microseconds before [captureUs], or null when [captureUs]
     * falls inside a pause, including one still open.
     */
    @Synchronized
    fun pausedBefore(captureUs: Long): Long? {
        if (openSinceUs in 0..captureUs) return null
        var total = 0L
        for ((start, end) in closed) {
            if (captureUs < start) continue
            if (captureUs < end) return null
            total += end - start
        }
        return total
    }
}
