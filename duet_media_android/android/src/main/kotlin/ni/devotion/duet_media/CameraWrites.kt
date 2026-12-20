package ni.devotion.duet_media

/**
 * Knows whether a camera still writes to its outputs.
 *
 * A camera that was told to stop has some frames on the way. A camera with an
 * old driver crashes the app when the recorder goes away before they arrive. Any
 * other reports an error for each, unless `MediaRecorder` takes them.
 *
 * Confined to the thread of the session.
 *
 * @param post runs a command in a moment of its own, on that thread
 * @param arm starts the timer that calls [ended] if the camera does not
 * @param disarm stops it
 */
internal class CameraWrites(
    private val post: (() -> Unit) -> Unit,
    private val arm: () -> Unit,
    private val disarm: () -> Unit,
) {
    private var isWriting = false
    private var waiting: (() -> Unit)? = null

    /** The camera was told to deliver frames, until [ended]. */
    fun began() {
        isWriting = true
    }

    /**
     * The camera has nothing to do. It also says so in the middle of its work,
     * such as around a photo, so this only counts for a command that waits.
     */
    fun paused() {
        if (waiting != null) ended()
    }

    /** The last frame arrived, or none can come any more. */
    fun ended() {
        isWriting = false
        val command = waiting ?: return
        waiting = null
        disarm()
        post(command)
    }

    /** Runs [command] once the camera writes nothing, or at once when it does not. */
    fun whenEnded(command: () -> Unit) {
        if (!isWriting) {
            command()
            return
        }
        waiting = command
        arm()
    }
}
