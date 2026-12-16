package ni.devotion.duet_media

/**
 * Decides when a recording stops by itself, for both camera sessions.
 *
 * Two kinds of recording use it: a manual one with a maximum duration, and one
 * started by a detection, which every new detection extends up to a hard cap.
 * A pause freezes the remaining time, so the limits measure recorded time.
 *
 * Every path that ends a recording, or a start that failed, must call [reset].
 * Otherwise a stale timer can stop the next recording, and a detection
 * recording that never started keeps later detections from starting one.
 *
 * Not thread safe: use it only on the thread that owns the session.
 *
 * @param now a monotonic clock in milliseconds
 * @param arm schedules the stop after a delay in milliseconds
 * @param disarm cancels a scheduled stop, and does nothing without one
 */
internal class RecordingAutoStop(
    private val now: () -> Long,
    private val arm: (Long) -> Unit,
    private val disarm: () -> Unit,
) {
    /** Whether the current recording was started by a detection. */
    var isDetectionRecording = false
        private set

    private var detectionStartMs = 0L
    private var stopAtMs: Long? = null
    private var pausedAtMs: Long? = null
    private var heldMs: Long? = null

    /** Marks the recording about to start as started by a detection. */
    fun beginDetectionRecording() {
        isDetectionRecording = true
        detectionStartMs = now()
    }

    /** Stops after [delayMs], or never when it is null. Replaces any timer. */
    fun schedule(delayMs: Long?) {
        disarm()
        stopAtMs = null
        if (pausedAtMs != null) {
            heldMs = delayMs
            return
        }
        if (delayMs == null) return
        stopAtMs = now() + delayMs
        arm(delayMs)
    }

    /**
     * Moves the stop of a detection recording to [windowMs] from now, but never
     * past [capMs] after its start. Null means no limit of that kind.
     */
    fun extendDetectionRecording(windowMs: Long?, capMs: Long?) {
        val at = pausedAtMs ?: now()
        val capLeftMs = capMs?.let { detectionStartMs + it - at }
        schedule(listOfNotNull(windowMs, capLeftMs).minOrNull()?.coerceAtLeast(0L))
    }

    /** Freezes the remaining time until [resume]. */
    fun pause() {
        if (pausedAtMs != null) return
        val at = now()
        heldMs = stopAtMs?.let { (it - at).coerceAtLeast(0L) }
        disarm()
        stopAtMs = null
        pausedAtMs = at
    }

    /** Continues with the time that was left at [pause]. */
    fun resume() {
        val since = pausedAtMs ?: return
        pausedAtMs = null
        detectionStartMs += now() - since
        val left = heldMs
        heldMs = null
        schedule(left)
    }

    /** Forgets the recording: cancels the timer and clears every mark. */
    fun reset() {
        disarm()
        isDetectionRecording = false
        stopAtMs = null
        pausedAtMs = null
        heldMs = null
    }
}
