package ni.devotion.duet_media

import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Bundle
import android.os.SystemClock
import android.view.Surface

/**
 * Records with MediaCodec (Surface input) + MediaMuxer, with the
 * microphone on a second track when [recordAudio] is set.
 *
 * What this buys over MediaRecorder, proven here:
 * - **Per-frame timestamp control** - pause is GAPLESS: paused frames are
 *   dropped at the muxer and every later frame's presentation time is
 *   shifted back by the accumulated pause, so the output plays through
 *   with no freeze and no wall-clock hole (MediaRecorder's pause leaves
 *   cadence hiccups on several OEM builds).
 * - **Direct codec surface** - the full MediaFormat key space (profiles,
 *   B-frames, bitrate modes) instead of MediaRecorder's fixed profile.
 *
 * Sound: [MicrophoneEncoder] writes AAC to the same [TrackMuxer], which
 * starts once both tracks exist, or with the picture alone when the sound
 * track has not appeared [SOUND_WAIT_MS] after the first frame. Video
 * frames encoded before that start are dropped up to the next keyframe.
 * Sound is written from the first picture on, mapped onto the camera's
 * clock, without what was captured during a pause and with the paused
 * time before it taken out, as the picture is.
 *
 * No max-duration/size info callbacks (the session's own auto-stop
 * timers cover duration).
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
    /** Timelapse factor (> 1.0): output pts run this much faster. */
    private val timelapseSpeed: Double? = null,
    /**
     * Frame rate declared on the encoder format. Must match what
     * the camera actually feeds the input surface - the muxed track's
     * declared rate is what players use for playback speed.
     */
    frameRate: Int = 30,
    /** Records the microphone into the file; ignored for a timelapse. */
    recordAudio: Boolean = false,
) : RecordingEngine {

    private val mime = if (videoCodec == "hevc") {
        MediaFormat.MIMETYPE_VIDEO_HEVC
    } else {
        MediaFormat.MIMETYPE_VIDEO_AVC
    }

    private val withSound = recordAudio && (timelapseSpeed ?: 0.0) <= 1.0

    private val encoder = MediaCodec.createEncoderByType(mime)
    private val muxer = TrackMuxer(
        outputPath, orientationHintDegrees, if (withSound) 2 else 1,
    )
    private val microphone: MicrophoneEncoder?

    override val surface: Surface

    private var drainThread: Thread? = null

    @Volatile private var closing = false
    @Volatile private var drainFailure: String? = null

    override val failure: String? get() = drainFailure

    // Pause state. [pausedUsTotal] is the cumulative pause time subtracted
    // from every written frame's pts; volatile because the camera thread
    // writes and the drain thread reads.
    @Volatile private var paused = false
    @Volatile private var pausedUsTotal = 0L
    private var pauseStartedMs = 0L

    // Drain-thread-only muxer state.
    private var trackIndex = -1
    private var framesWritten = 0L
    private var lastWrittenPtsUs = -1L
    private var firstPtsUs = -1L
    private var awaitingKeyframe = false
    private var syncRequested = false
    private var firstHeldAtMs = -1L

    private val soundPauses = PauseWindows()
    @Volatile private var videoStartUs = -1L
    @Volatile private var clockOffsetUs = 0L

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
        microphone = try {
            if (withSound) {
                MicrophoneEncoder(muxer, ::soundPtsUs)
            } else {
                null
            }
        } catch (e: Exception) {
            encoder.release()
            surface.release()
            muxer.release(finalize = false)
            throw e
        }
    }

    override fun start() {
        encoder.start()
        microphone?.start()
        drainThread = Thread({ drainLoop() }, "MediaCodecRecorder-drain")
            .apply { start() }
    }

    override fun pause() {
        if (paused) return
        pauseStartedMs = SystemClock.elapsedRealtime()
        soundPauses.pause(System.nanoTime() / 1000L)
        paused = true
    }

    override fun resume() {
        if (!paused) return
        pausedUsTotal +=
            (SystemClock.elapsedRealtime() - pauseStartedMs) * 1000L
        soundPauses.resume(System.nanoTime() / 1000L)
        paused = false
        encoder.setParameters(
            Bundle().apply {
                putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
            },
        )
    }

    override fun stopAndRelease(): Boolean {
        microphone?.stopAndRelease()
        try {
            // EOS flows through the drain loop, which exits on the flagged
            // buffer; the join bounds a hung codec instead of hanging the
            // camera thread with it.
            encoder.signalEndOfInputStream()
        } catch (_: Exception) {
            // start() never ran or the codec already died - fall through
            // to teardown; framesWritten stays 0.
        }
        drainThread?.join(DRAIN_JOIN_TIMEOUT_MS)
        if (drainThread?.isAlive == true) drainFailure = "The encoder did not finish in time"
        drainThread = null
        return releaseAll(stopMuxer = framesWritten > 0)
    }

    override fun abandonAndRelease() {
        // No EOS: nothing must be finalized. The drain thread exits on the
        // codec stop below (dequeue throws -> loop ends).
        microphone?.stopAndRelease()
        releaseAll(stopMuxer = false)
        drainThread?.join(DRAIN_JOIN_TIMEOUT_MS)
        drainThread = null
    }

    /** True when the file is finished; see [TrackMuxer.release]. */
    private fun releaseAll(stopMuxer: Boolean): Boolean {
        closing = true
        try {
            encoder.stop()
        } catch (_: Exception) {
        }
        encoder.release()
        val isPlayable = muxer.release(finalize = stopMuxer)
        surface.release()
        return isPlayable
    }

    /**
     * Maps a microphone capture time (monotonic clock, microseconds) onto
     * the file's timeline, or null to drop it: captured during a pause,
     * before the first picture was written, or earlier than it.
     */
    private fun soundPtsUs(captureUs: Long): Long? {
        val start = videoStartUs
        if (start < 0) return null
        val paused = soundPauses.pausedBefore(captureUs) ?: return null
        val pts = captureUs + clockOffsetUs - paused
        return pts.takeIf { it >= start }
    }

    /**
     * Camera timestamps run on the monotonic or the boot clock depending
     * on the device. The first written frame tells which: whichever clock
     * reads closer to it now. The microphone runs on the monotonic one.
     */
    private fun alignSoundClock(frameUs: Long) {
        val monotonicUs = System.nanoTime() / 1000L
        val bootUs = SystemClock.elapsedRealtimeNanos() / 1000L
        val onBootClock =
            Math.abs(frameUs - bootUs) < Math.abs(frameUs - monotonicUs)
        clockOffsetUs = if (onBootClock) bootUs - monotonicUs else 0L
    }

    /**
     * The next written frame has to be a keyframe, because the frames that the
     * others build on were dropped.
     */
    private fun requireKeyframe() {
        awaitingKeyframe = true
        syncRequested = false
    }

    /**
     * True when a frame must be dropped because the muxer is not running
     * yet, or because frames were dropped for that reason and this one is
     * not the keyframe a fresh start needs.
     */
    private fun holdFrame(info: MediaCodec.BufferInfo): Boolean {
        if (!muxer.started) {
            awaitingKeyframe = true
            val now = SystemClock.elapsedRealtime()
            if (firstHeldAtMs < 0) firstHeldAtMs = now
            if (now - firstHeldAtMs > SOUND_WAIT_MS) muxer.abandonTrack()
            return true
        }
        if (!awaitingKeyframe) return false
        if (info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0) {
            awaitingKeyframe = false
            return false
        }
        if (!syncRequested) {
            syncRequested = true
            encoder.setParameters(
                Bundle().apply {
                    putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
                },
            )
        }
        return true
    }

    /**
     * Owns every post-start encoder/muxer interaction: waits for encoded
     * buffers, starts the muxer on the format-changed signal, rewrites
     * presentation times for gapless pause, and exits on the EOS buffer
     * (or when teardown stops the codec under it). Nothing may be thrown out
     * of here, that would end the app. A full disk ends up here, for example.
     */
    private fun drainLoop() {
        try {
            drainLoopBody()
        } catch (e: Exception) {
            if (!closing) drainFailure = e.message ?: e.toString()
        }
    }

    private fun drainLoopBody() {
        val info = MediaCodec.BufferInfo()
        while (true) {
            val index = encoder.dequeueOutputBuffer(info, DEQUEUE_TIMEOUT_US)
            when {
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    trackIndex = muxer.addTrack(encoder.outputFormat)
                    android.util.Log.i("DuetMedia", "codec video track added")
                }
                index >= 0 -> {
                    val buffer = encoder.getOutputBuffer(index) ?: run {
                        encoder.releaseOutputBuffer(index, false)
                        return
                    }
                    val isConfig =
                        info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    val dropped = paused
                    if (dropped) requireKeyframe()
                    if (!isConfig && info.size > 0 && !dropped && !holdFrame(info)) {
                        // Gapless pause: shift by the accumulated pause and
                        // keep the stream strictly monotonic (a frame that
                        // straddled the resume boundary could otherwise
                        // step backwards). Timelapse then compresses
                        // the stream around the first written frame:
                        // pts' = first + (pts - first) / speed.
                        if (framesWritten == 0L) alignSoundClock(info.presentationTimeUs)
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
                        muxer.write(trackIndex, buffer, info)
                        lastWrittenPtsUs = pts
                        if (framesWritten == 0L) videoStartUs = pts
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

        /** How long the picture waits for the sound track to appear. */
        private const val SOUND_WAIT_MS = 2_000L
    }
}
