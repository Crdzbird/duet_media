package ni.devotion.duet_media

import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/**
 * Delivers capture events in the order they were sent, on a thread of its own.
 *
 * Some events need slow work first, such as the thumbnail of a recording or
 * the file of a photo. That work runs here instead of on the camera thread,
 * which is then free to bring the preview back. Later events wait for it, so an
 * app never sees the state that follows a recording before its file.
 *
 * @param deliver hands one event to Dart; must be safe to call from any thread
 */
internal class EventLane(private val deliver: (ApiCaptureEvent) -> Unit) {
    private val worker = ThreadPoolExecutor(
        1, 1, IDLE_SECONDS, TimeUnit.SECONDS, LinkedBlockingQueue(),
    ) { task -> Thread(task, "DuetMedia-Events").apply { isDaemon = true } }
        .apply { allowCoreThreadTimeOut(true) }

    /** Delivers [event] after everything sent before it. */
    fun send(event: ApiCaptureEvent) = run { deliver(event) }

    /**
     * Runs [work] after everything sent before it. It may hand out events with
     * the function it receives; they are delivered at that point. A failure is
     * delivered as an error event, because nothing else would see it.
     */
    fun run(work: ((ApiCaptureEvent) -> Unit) -> Unit) {
        worker.execute {
            try {
                work(deliver)
            } catch (e: Exception) {
                deliver(
                    ApiCaptureEvent(
                        type = "error", code = "operation_error", message = e.message,
                    ),
                )
            }
        }
    }

    private companion object {
        const val IDLE_SECONDS = 10L
    }
}
