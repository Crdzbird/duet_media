package ni.devotion.duet_media

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import java.io.File
import java.io.FileOutputStream

/** Writes a poster image next to a finished recording. */
internal object RecordingThumbnail {

    /**
     * Saves the middle frame of [videoPath] as `<video>.thumb.jpg` and returns
     * its path. The first frames are often still settling their exposure.
     * Null on any failure: a missing thumbnail must never cost the file event.
     */
    fun create(videoPath: String): String? =
        runCatching { save(videoPath) }.getOrNull()

    private fun save(videoPath: String): String? {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(videoPath)
            val durationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
            val frame = retriever.getFrameAtTime(durationMs * 1000L / 2L)
                ?: return null
            val file = File("$videoPath.thumb.jpg")
            FileOutputStream(file).use {
                frame.compress(Bitmap.CompressFormat.JPEG, QUALITY, it)
            }
            frame.recycle()
            return file.absolutePath
        } finally {
            retriever.release()
        }
    }

    private const val QUALITY = 80
}
