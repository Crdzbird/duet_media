package ni.devotion.duet_media

/**
 * The recording of a session, from the request to the finished file.
 *
 * A start takes two steps, because the cameras need a new capture session
 * first: [reserve] keeps a second start out, and [start] runs once the cameras
 * deliver. A stop that comes in between only marks the start, and the session
 * ends it when the cameras are ready.
 *
 * Every end goes through this class, so the limits are always cleared and the
 * background service always stops.
 *
 * Confined to the thread that owns the session.
 */
internal class SessionRecorder(
    private val events: CameraSessionManager,
    val autoStop: RecordingAutoStop,
) {
    private enum class Phase { IDLE, STARTING, CANCELLED, RECORDING, PAUSED }

    private var phase = Phase.IDLE

    /** The app stopped a recording that had not started, and waits for a file. */
    private var isAwaited = false

    /** The encoders, from the moment they are prepared. */
    var current: ActiveRecording? = null
        private set

    /** A recording runs or is about to. */
    val isBusy: Boolean get() = phase != Phase.IDLE

    /** Frames are recorded, or would be without a pause. */
    val isRunning: Boolean get() = phase == Phase.RECORDING || phase == Phase.PAUSED

    /** The app stopped a recording that had not started yet. */
    val isCancelled: Boolean get() = phase == Phase.CANCELLED

    /** Claims the recording. False when there is one already. */
    fun reserve(): Boolean {
        if (isBusy) return false
        phase = Phase.STARTING
        return true
    }

    fun prepared(recording: ActiveRecording) {
        current = recording
    }

    /** Starts the encoders, unless they run already. */
    fun start() {
        if (isRunning) return
        current?.start()
        phase = Phase.RECORDING
        events.sendStateChanged("recording")
    }

    fun pause() {
        if (phase != Phase.RECORDING) return
        current?.pause()
        phase = Phase.PAUSED
        autoStop.pause()
        events.sendStateChanged("paused")
    }

    fun resume() {
        if (phase != Phase.PAUSED) return
        current?.resume()
        phase = Phase.RECORDING
        autoStop.resume()
        events.sendStateChanged("recording")
    }

    /**
     * Ends the recording and announces its files, then what went wrong. False when none runs; one
     * that is starting is then cancelled.
     *
     * @param forApp the app asked for it, and not a limit or a detection
     */
    fun stop(forApp: Boolean = false): Boolean {
        autoStop.reset()
        if (!isRunning) {
            if (phase == Phase.STARTING) phase = Phase.CANCELLED
            if (forApp) isAwaited = isCancelled
            return false
        }
        val result = current?.finish()
        ended()
        announce(result)
        result?.failures?.forEach {
            events.sendError("recording_failed", it.message, it.cameraId)
        }
        return true
    }

    /**
     * Ends the recording because of an error. What was filmed is finished and
     * announced first; a recording that never started leaves no file.
     */
    fun fail(code: String, message: String, cameraId: String? = null) {
        val result = if (isRunning) current?.finish() else null
        if (!isRunning) current?.abandon()
        announce(result)
        events.sendError(code, message, cameraId)
        ended()
    }

    /** Ends a recording for good while the session closes, without events. */
    fun close() {
        if (isRunning) current?.finish()
        if (!isRunning) current?.abandon()
        ended()
    }

    /**
     * Drops a start that can no longer complete. Never ends a recording. An
     * app that stopped it waits for a file, so it hears that none comes.
     */
    fun abandonStart() {
        if (!isBusy || isRunning) return
        val tellsApp = isAwaited
        current?.abandon()
        ended()
        if (tellsApp) events.sendError("recording_failed", STOPPED_TOO_EARLY)
    }

    /** Tells that no recording comes, for a request that was refused. */
    fun refused() {
        if (!isBusy) ended()
    }

    private fun announce(result: ActiveRecording.Result?) = result?.playable?.forEach {
        events.sendVideoFileReady(it.file.path, it.cameraId)
    }

    private fun ended() {
        current = null
        phase = Phase.IDLE
        isAwaited = false
        autoStop.reset()
        events.onRecordingEnded()
    }

    private companion object {
        const val STOPPED_TOO_EARLY = "The recording was stopped before it started"
    }
}
