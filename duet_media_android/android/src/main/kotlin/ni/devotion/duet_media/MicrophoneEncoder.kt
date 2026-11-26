package ni.devotion.duet_media

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.AudioTimestamp
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaRecorder

/**
 * The sound leg of [MediaCodecRecorder]: microphone PCM from an
 * [AudioRecord], encoded to AAC with a [MediaCodec] and written to the
 * shared [TrackMuxer], with the format MediaRecorder records (AAC-LC,
 * 44.1 kHz, mono, 128 kbit/s).
 *
 * The constructor opens the microphone and throws when it cannot, so a
 * recording that asked for sound fails to start as a MediaRecorder one
 * does. Once running, a microphone or encoder failure abandons the audio
 * track and the picture is still written.
 *
 * Each PCM chunk is stamped with its capture time on the monotonic clock
 * ([AudioRecord.getTimestamp], or the read time when the device gives
 * none), which the AAC encoder carries to its output. [outputPts] maps
 * that time onto the file's timeline, or returns null to drop the sound
 * (captured during a pause or before the first picture).
 */
@SuppressLint("MissingPermission")
internal class MicrophoneEncoder(
    private val muxer: TrackMuxer,
    private val outputPts: (Long) -> Long?,
) {
    private val minBuffer = AudioRecord.getMinBufferSize(
        SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
    )
    private val record = AudioRecord(
        MediaRecorder.AudioSource.MIC,
        SAMPLE_RATE,
        AudioFormat.CHANNEL_IN_MONO,
        AudioFormat.ENCODING_PCM_16BIT,
        maxOf(minBuffer, CHUNK_BYTES) * 4,
    )
    private val encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
    private var thread: Thread? = null

    @Volatile
    private var running = false
    private var track = -1
    private var framesRead = 0L
    private var lastPtsUs = -1L
    private var lastCaptureUs = 0L

    init {
        if (minBuffer <= 0 || record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            encoder.release()
            throw IllegalStateException("microphone unavailable")
        }
        val format = MediaFormat.createAudioFormat(
            MediaFormat.MIMETYPE_AUDIO_AAC, SAMPLE_RATE, 1,
        ).apply {
            setInteger(
                MediaFormat.KEY_AAC_PROFILE,
                MediaCodecInfo.CodecProfileLevel.AACObjectLC,
            )
            setInteger(MediaFormat.KEY_BIT_RATE, BIT_RATE)
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, CHUNK_BYTES)
        }
        encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
    }

    /** Starts the microphone and the encoding thread. */
    fun start() {
        encoder.start()
        record.startRecording()
        running = true
        thread = Thread({ runGuarded() }, "MicrophoneEncoder").apply { start() }
    }

    /**
     * Stops reading, drains what is encoded and releases the microphone
     * and the encoder. Bounded so a stuck codec cannot hang the caller.
     */
    fun stopAndRelease() {
        running = false
        thread?.join(JOIN_TIMEOUT_MS)
        thread = null
        runCatching { record.stop() }
        record.release()
        runCatching { encoder.stop() }
        encoder.release()
    }

    private fun runGuarded() {
        runCatching { loop() }
        if (track < 0) muxer.abandonTrack()
    }

    private fun loop() {
        val chunk = ByteArray(CHUNK_BYTES)
        val info = MediaCodec.BufferInfo()
        val stamp = AudioTimestamp()
        while (running) {
            val read = record.read(chunk, 0, chunk.size)
            if (read < 0) throw IllegalStateException("microphone read failed: $read")
            val ptsUs = captureTimeUs(stamp, read)
            lastCaptureUs = ptsUs
            framesRead += read / BYTES_PER_FRAME
            if (read > 0) queue(chunk, read, ptsUs, 0)
            drain(info, endOfStream = false)
        }
        queue(chunk, 0, lastCaptureUs, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        drain(info, endOfStream = true)
    }

    private fun captureTimeUs(stamp: AudioTimestamp, read: Int): Long {
        val fromStamp =
            record.getTimestamp(stamp, AudioTimestamp.TIMEBASE_MONOTONIC) ==
                AudioRecord.SUCCESS
        if (fromStamp) {
            return stamp.nanoTime / 1000L +
                (framesRead - stamp.framePosition) * 1_000_000L / SAMPLE_RATE
        }
        val chunkUs = (read / BYTES_PER_FRAME) * 1_000_000L / SAMPLE_RATE
        return System.nanoTime() / 1000L - chunkUs
    }

    private fun queue(chunk: ByteArray, size: Int, ptsUs: Long, flags: Int) {
        val index = encoder.dequeueInputBuffer(DEQUEUE_TIMEOUT_US)
        if (index < 0) return
        val input = encoder.getInputBuffer(index) ?: return
        input.clear()
        input.put(chunk, 0, size)
        encoder.queueInputBuffer(index, 0, size, ptsUs, flags)
    }

    private fun drain(info: MediaCodec.BufferInfo, endOfStream: Boolean) {
        val deadline = System.nanoTime() + EOS_TIMEOUT_NS
        while (true) {
            val index = encoder.dequeueOutputBuffer(info, DEQUEUE_TIMEOUT_US)
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = muxer.addTrack(encoder.outputFormat)
                continue
            }
            if (index < 0) {
                if (!endOfStream || System.nanoTime() > deadline) return
                continue
            }
            write(index, info)
            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
        }
    }

    private fun write(index: Int, info: MediaCodec.BufferInfo) {
        val buffer = encoder.getOutputBuffer(index)
        val isConfig = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
        val pts = outputPts(info.presentationTimeUs)
        if (buffer != null && !isConfig && info.size > 0 && pts != null && track >= 0) {
            info.presentationTimeUs = pts.coerceAtLeast(lastPtsUs + 1)
            if (muxer.write(track, buffer, info)) lastPtsUs = info.presentationTimeUs
        }
        encoder.releaseOutputBuffer(index, false)
    }

    companion object {
        private const val SAMPLE_RATE = 44_100
        private const val BIT_RATE = 128_000
        private const val BYTES_PER_FRAME = 2
        private const val CHUNK_BYTES = 1024 * BYTES_PER_FRAME
        private const val DEQUEUE_TIMEOUT_US = 10_000L
        private const val EOS_TIMEOUT_NS = 500_000_000L
        private const val JOIN_TIMEOUT_MS = 2_000L
    }
}
