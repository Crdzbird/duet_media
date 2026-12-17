package ni.devotion.duet_media

import android.media.MediaCodec
import android.media.MediaFormat
import android.media.MediaMuxer
import java.nio.ByteBuffer

/**
 * One MP4 [MediaMuxer] shared by the video drain thread and the
 * microphone thread of a [MediaCodecRecorder].
 *
 * A muxer takes every track before it starts, so this starts it once
 * [expectedTracks] tracks were added. A track whose encoder can no
 * longer deliver calls [abandonTrack], so a dead microphone costs the
 * file its sound and never its picture. Samples written before the start
 * are refused, and every call is serialized because the two threads
 * write concurrently.
 */
internal class TrackMuxer(
    outputPath: String,
    orientationHintDegrees: Int,
    private var expectedTracks: Int,
) {
    private val muxer =
        MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private var addedTracks = 0
    private var finished = false

    /** True once every expected track is added and samples are accepted. */
    @Volatile
    var started = false
        private set

    init {
        muxer.setOrientationHint(orientationHintDegrees)
    }

    /** Adds a track and starts the muxer when it was the last one awaited. */
    @Synchronized
    fun addTrack(format: MediaFormat): Int {
        val index = muxer.addTrack(format)
        addedTracks++
        startWhenComplete()
        return index
    }

    /** Gives up a track that was expected but will never be added. */
    @Synchronized
    fun abandonTrack() {
        if (started || finished) return
        expectedTracks--
        startWhenComplete()
    }

    /** Writes one sample; false when the muxer is not running. */
    @Synchronized
    fun write(track: Int, buffer: ByteBuffer, info: MediaCodec.BufferInfo): Boolean {
        if (!started || finished) return false
        muxer.writeSampleData(track, buffer, info)
        return true
    }

    /**
     * Releases the muxer, after finishing the file when [finalize]. True when
     * the file was finished and can be played.
     */
    @Synchronized
    fun release(finalize: Boolean): Boolean {
        if (finished) return false
        finished = true
        val isPlayable = finalize && started && runCatching { muxer.stop() }.isSuccess
        runCatching { muxer.release() }
        return isPlayable
    }

    private fun startWhenComplete() {
        if (started || expectedTracks <= 0 || addedTracks < expectedTracks) return
        muxer.start()
        started = true
    }
}
