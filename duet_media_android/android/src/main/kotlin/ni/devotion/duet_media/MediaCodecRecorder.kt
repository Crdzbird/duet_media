package ni.devotion.duet_media

import android.media.MediaCodec
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Bundle
import android.os.SystemClock
import android.view.Surface

/**
 * The P3.4 spike engine: MediaCodec (Surface input) + MediaMuxer.
 *
 * What this buys over MediaRecorder, proven here:
 * - **Per-frame timestamp control** — pause is GAPLESS: paused frames are
 *   dropped at the muxer and every later frame's presentation time is
 *   shifted back by the accumulated pause, so the output plays through
 *   with no freeze and no wall-clock hole (MediaRecorder's pause leaves
 *   cadence hiccups on several OEM builds). This same drain-loop seam is
 *   where F3.1's composited-dual GL stage will plug in.
 * - **Direct codec surface** — the full MediaFormat key space (profiles,
 *   B-frames, bitrate modes) instead of MediaRecorder's fixed profile.
 *
 * Deliberate spike limits (the verdict data, not oversights):
 * - VIDEO-ONLY. Audio parity needs an AudioRecord -> AAC encoder ->
 *   muxer leg with cross-track timestamp alignment — the bulk of the
 *   remaining work if this engine is promoted.
 * - No max-duration/size info callbacks (the session's own auto-stop
 *   timers cover duration).
 *
 * Threading: the constructor, [start], [pause], [resume] and the stop
 * methods run on the session's camera thread. The drain loop owns every
 * post-start encoder/muxer call on its own thread and is joined by
 * [stopAndRelease].
 */
internal class MediaCodecRecorder(
    outputPath: String,
    width: Int,
    height: Int,
    bitrate: Int,
    videoCodec: String?,
    orientationHintDegrees: Int,
    /** Timelapse factor (F3.2, > 1.0): output pts run this much faster. */
    private val timelapseSpeed: Double? = null,
    /**
     * Frame rate declared on the encoder format (F3.2). Must match what
     * the camera actually feeds the input surface — the muxed track's
     * declared rate is what players use for playback speed.
     */
    frameRate: Int = 30,
) : RecordingEngine {

    private val mime = if (videoCodec == "hevc") {
        MediaFormat.MIMETYPE_VIDEO_HEVC
    } else {
        MediaFormat.MIMETYPE_VIDEO_AVC
    }

    private val encoder = MediaCodec.createEncoderByType(mime)
    private val muxer =
        MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

    override val surface: Surface

    private var drainThread: Thread? = null

    // Pause state. [pausedUsTotal] is the cumulative pause time subtracted
    // from every written frame's pts; volatile because the camera thread
    // writes and the drain thread reads.
    @Volatile private var paused = false
    @Volatile private var pausedUsTotal = 0L
    private var pauseStartedMs = 0L

    // Drain-thread-only muxer state.
    private var trackIndex = -1
    private var muxerStarted = false
    private var framesWritten = 0L
    private var lastWrittenPtsUs = -1L
    private var firstPtsUs = -1L

    init {
        val format = MediaFormat.createVideoFormat(mime, width, height).apply {
            setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                android.media.MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
            )
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, frameRate)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        encoder.configure(
            format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE,
        )
        surface = encoder.createInputSurface()
        muxer.setOrientationHint(orientationHintDegrees)
    }

    override fun start() {
        encoder.start()
        drainThread = Thread({ drainLoop() }, "MediaCodecRecorder-drain")
            .apply { start() }
    }

    override fun pause() {
        if (paused) return
        pauseStartedMs = SystemClock.elapsedRealtime()
        paused = true
    }

    override fun resume() {
        if (!paused) return
        pausedUsTotal +=
            (SystemClock.elapsedRealtime() - pauseStartedMs) * 1000L
        paused = false
        // The frames dropped while paused may include the group's
        // keyframe; force a fresh one so the first written frame after
        // the resume is decodable.
        encoder.setParameters(
            Bundle().apply {
                putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
            },
        )
    }

    override fun stopAndRelease(): Boolean {
        try {
            // EOS flows through the drain loop, which exits on the flagged
            // buffer; the join bounds a hung codec instead of hanging the
            // camera thread with it.
            encoder.signalEndOfInputStream()
        } catch (_: Exception) {
            // start() never ran or the codec already died — fall through
            // to teardown; framesWritten stays 0.
        }
        drainThread?.join(DRAIN_JOIN_TIMEOUT_MS)
        drainThread = null
        val finalized = framesWritten > 0
        releaseAll(stopMuxer = finalized)
        return finalized
    }

    override fun abandonAndRelease() {
        // No EOS: nothing must be finalized. The drain thread exits on the
        // codec stop below (dequeue throws -> loop ends).
        releaseAll(stopMuxer = false)
        drainThread?.join(DRAIN_JOIN_TIMEOUT_MS)
        drainThread = null
    }

    private fun releaseAll(stopMuxer: Boolean) {
        try {
            encoder.stop()
        } catch (_: Exception) {
        }
        encoder.release()
        try {
            if (stopMuxer && muxerStarted) muxer.stop()
        } catch (_: Exception) {
        }
        muxer.release()
        surface.release()
    }

    /**
     * Owns every post-start encoder/muxer interaction: waits for encoded
     * buffers, starts the muxer on the format-changed signal, rewrites
     * presentation times for gapless pause, and exits on the EOS buffer
     * (or when teardown stops the codec under it).
     */
    private fun drainLoop() {
        // The whole loop is guarded: teardown can stop the codec/muxer
        // under any call here, and an uncaught exception on this thread
        // would kill the app process, not just the recording.
        try {
            drainLoopBody()
        } catch (_: Exception) {
        }
    }

    private fun drainLoopBody() {
        val info = MediaCodec.BufferInfo()
        while (true) {
            val index = try {
                encoder.dequeueOutputBuffer(info, DEQUEUE_TIMEOUT_US)
            } catch (_: Exception) {
                return // codec stopped by teardown
            }
            when {
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    trackIndex = muxer.addTrack(encoder.outputFormat)
                    muxer.start()
                    muxerStarted = true
                    android.util.Log.i("DuetMedia", "codec muxer started")
                }
                index >= 0 -> {
                    val buffer = encoder.getOutputBuffer(index) ?: run {
                        encoder.releaseOutputBuffer(index, false)
                        return
                    }
                    val isConfig =
                        info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    if (!isConfig && info.size > 0 && muxerStarted && !paused) {
                        // Gapless pause: shift by the accumulated pause and
                        // keep the stream strictly monotonic (a frame that
                        // straddled the resume boundary could otherwise
                        // step backwards). Timelapse (F3.2) then compresses
                        // the stream around the first written frame:
                        // pts' = first + (pts - first) / speed.
                        var adjusted = info.presentationTimeUs - pausedUsTotal
                        val speed = timelapseSpeed
                        if (speed != null && speed > 1.0) {
                            if (firstPtsUs < 0) firstPtsUs = adjusted
                            adjusted = firstPtsUs +
                                ((adjusted - firstPtsUs) / speed).toLong()
                        }
                        val pts = adjusted
                            .coerceAtLeast(lastWrittenPtsUs + 1)
                        info.presentationTimeUs = pts
                        muxer.writeSampleData(trackIndex, buffer, info)
                        lastWrittenPtsUs = pts
                        framesWritten++
                        if (framesWritten == 1L) {
                            android.util.Log.i(
                                "DuetMedia", "codec first frame written",
                            )
                        }
                    }
                    val eos =
                        info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                    encoder.releaseOutputBuffer(index, false)
                    if (eos) return
                }
                // INFO_TRY_AGAIN_LATER: loop and wait for the next buffer.
            }
        }
    }

    companion object {
        private const val DEQUEUE_TIMEOUT_US = 10_000L
        private const val DRAIN_JOIN_TIMEOUT_MS = 2_000L
    }
}
