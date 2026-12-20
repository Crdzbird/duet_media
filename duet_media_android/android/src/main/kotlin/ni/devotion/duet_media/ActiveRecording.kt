package ni.devotion.duet_media

import android.view.Surface
import java.io.File

/**
 * The encoders of one recording and the surfaces the cameras draw on.
 *
 * @param surfaces the surface of each camera, by camera id
 */
internal class ActiveRecording(
    private val takes: List<Take>,
    private val surfaces: Map<String, Surface>,
) {
    /** One encoder and the [file] it writes for [cameraId]. */
    class Take(val engine: RecordingEngine, val file: File, val cameraId: String)

    fun surfaceOf(cameraId: String): Surface = surfaces.getValue(cameraId)

    /** See [RecordingEngine.needsQuietCamera]. */
    val needsQuietCamera: Boolean get() = takes.any { it.engine.needsQuietCamera }

    fun start() = takes.forEach { it.engine.start() }

    fun pause() = takes.forEach { it.engine.pause() }

    fun resume() = takes.forEach { it.engine.resume() }

    /** What [finish] leaves: the playable files, and what went wrong where. */
    class Result(val playable: List<Take>, val failures: List<Failure>)

    /** Why the recording of [cameraId] is cut short or missing. */
    class Failure(val cameraId: String, val message: String)

    /** Ends every file. The ones that cannot be played are deleted. */
    fun finish(): Result {
        val (playable, broken) = takes.partition { it.engine.stopAndRelease() }
        broken.forEach { it.file.delete() }
        val failures = takes.mapNotNull { take ->
            val missing = NOTHING_RECORDED.takeIf { take in broken }
            (take.engine.failure ?: missing)?.let { Failure(take.cameraId, it) }
        }
        return Result(playable, failures)
    }

    /** Throws everything away. For a recording that never started. */
    fun abandon() = takes.forEach {
        it.engine.abandonAndRelease()
        it.file.delete()
    }

    private companion object {
        const val NOTHING_RECORDED = "The recording has no video that can be played"
    }
}
