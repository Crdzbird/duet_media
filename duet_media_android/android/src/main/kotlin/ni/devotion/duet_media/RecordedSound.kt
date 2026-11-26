package ni.devotion.duet_media

import android.media.MediaExtractor
import android.media.MediaFormat
import java.nio.ByteBuffer

/**
 * Reads a finished recording to say whether it holds sound, for the
 * `hasAudio` of the videoFileReady event. Judged from the file itself,
 * so the answer holds for every engine and for both files of a dual
 * recording, whatever the microphone did while it ran.
 */
internal object RecordedSound {

    /** True when the file at [path] has an audio track with a sample. */
    fun isIn(path: String): Boolean = runCatching { hasAudioSample(path) }
        .getOrDefault(false)

    private fun hasAudioSample(path: String): Boolean {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(path)
            val track = (0 until extractor.trackCount).firstOrNull { index ->
                extractor.getTrackFormat(index)
                    .getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            } ?: return false
            extractor.selectTrack(track)
            return extractor.readSampleData(ByteBuffer.allocate(SAMPLE_BYTES), 0) > 0
        } finally {
            extractor.release()
        }
    }

    private const val SAMPLE_BYTES = 64 * 1024
}
