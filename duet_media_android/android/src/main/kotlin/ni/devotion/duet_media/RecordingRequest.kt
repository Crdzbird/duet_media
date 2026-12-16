package ni.devotion.duet_media

import android.content.Context
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * What the app, or a detection, asked a recording to be. Null keeps the
 * default.
 *
 * @param maxDurationMs stops the recording by itself after this time. A
 *   detection leaves it null, because it sets and extends the limit itself.
 * @param engine `mediaCodec` for the experimental engine, anything else for
 *   `MediaRecorder`
 * @param composite records both cameras into one video
 */
internal class RecordingRequest(
    val folder: String? = null,
    val bitrate: Long? = null,
    val maxDurationMs: Long? = null,
    val audioEnabled: Boolean? = null,
    val codec: String? = null,
    val engine: String? = null,
    timelapseSpeed: Double? = null,
    val composite: ApiCompositeConfig? = null,
) {
    /** How many times faster the video plays, or null for real time. */
    val speed: Double? = timelapseSpeed?.takeIf { it > 1.0 }

    /** A time lapse has no sound: sped up it would only be noise. */
    val hasSound: Boolean get() = audioEnabled != false && speed == null
}

/** The videos of one recording, which share a folder and a time stamp. */
internal class VideoFiles(context: Context, folder: String?) {
    private val target = folder?.let(::File) ?: context.cacheDir
    private val time = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())

    fun named(suffix: String): File {
        if (!target.exists()) target.mkdirs()
        return File(target, "VID_${time}_$suffix.mp4")
    }
}
