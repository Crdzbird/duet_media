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

    fun start() = takes.forEach { it.engine.start() }

    fun pause() = takes.forEach { it.engine.pause() }

    fun resume() = takes.forEach { it.engine.resume() }

    /** Ends every file and returns the playable ones; the others are deleted. */
    fun finish(): List<Take> {
        val (playable, broken) = takes.partition { it.engine.stopAndRelease() }
        broken.forEach { it.file.delete() }
        return playable
    }

    /** Throws everything away. For a recording that never started. */
    fun abandon() = takes.forEach {
        it.engine.abandonAndRelease()
        it.file.delete()
    }
}
