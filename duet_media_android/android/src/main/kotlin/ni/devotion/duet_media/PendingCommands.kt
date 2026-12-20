package ni.devotion.duet_media

/**
 * Keeps the commands that arrive while a camera cannot run them yet.
 *
 * A camera needs a moment to open, and again whenever it gets other outputs. An
 * app does not see that: it may take a photo right after it started the
 * preview. Such a command waits here and runs when the camera is ready. When
 * the camera does not get ready, the command runs as well and reports why.
 *
 * Confined to the thread of the session.
 *
 * @param arm starts the timer that calls [settled] if nothing else does
 * @param disarm stops it
 * @param onError receives the message of an exception that a command threw
 */
internal class PendingCommands(
    private val arm: () -> Unit,
    private val disarm: () -> Unit,
    private val onError: (String) -> Unit,
) {
    private class Command(val needsSession: Boolean, val run: () -> Unit)

    private val waiting = mutableListOf<Command>()
    private var isOpening = false
    private var isSettling = false

    /** The camera starts to open. */
    fun opening() {
        isOpening = true
        settling()
    }

    /** The camera gets a new capture session. */
    fun settling() {
        isSettling = true
        disarm()
        arm()
    }

    /** The camera takes recordings again, but may still have no session. */
    fun opened() {
        isOpening = false
        val (ready, later) = waiting.partition { !it.needsSession || !isSettling }
        waiting.clear()
        waiting += later
        ready.forEach(::runNow)
    }

    /** The camera runs, or it will not: runs what has waited, in its order. */
    fun settled() {
        isOpening = false
        isSettling = false
        disarm()
        val commands = waiting.toList()
        waiting.clear()
        for (command in commands) {
            if (command.needsSession && isSettling) waiting += command else runNow(command)
        }
    }

    /** Runs [command] as soon as there is a capture session, such as a photo. */
    fun whenSettled(command: () -> Unit) = submit(Command(needsSession = true, command), isSettling)

    /**
     * Runs [command] as soon as the camera is open. For a recording, which makes
     * a capture session of its own and can interrupt one that is being made.
     */
    fun whenOpen(command: () -> Unit) = submit(Command(needsSession = false, command), isOpening)

    private fun submit(command: Command, waits: Boolean) {
        if (waits) waiting += command else command.run()
    }

    private fun runNow(command: Command) {
        try {
            command.run()
        } catch (e: Exception) {
            onError(e.message ?: "Unknown error")
        }
    }
}
