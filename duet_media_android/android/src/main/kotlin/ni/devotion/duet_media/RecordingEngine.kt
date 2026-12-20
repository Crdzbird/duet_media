package ni.devotion.duet_media

import android.media.MediaRecorder
import android.os.Build
import android.view.Surface

/**
 * What encodes a recording.
 *
 * The session records by adding [surface] to its capture session and
 * driving the lifecycle below - it never sees which encoder stack is
 * behind it. Two engines exist:
 *
 * - [MediaRecorderEngine]: the production default. Full-featured (audio,
 *   max-duration/size info callbacks) but a black box: no per-frame
 *   control, coarse pause behavior, and the codec surface is limited to
 *   what MediaRecorder exposes.
 * - [MediaCodecRecorder]: MediaCodec + MediaMuxer with
 *   the encoder's input Surface and the microphone on a second track,
 *   with per-frame timestamp control and so a pause without a gap.
 *
 * All methods run on the session's camera thread, matching every other
 * recording field's confinement.
 */
internal interface RecordingEngine {
    /** The Surface the camera renders recording frames into. */
    val surface: Surface

    /**
     * Whether the camera must write nothing any more when this stops; see
     * [CameraWrites]. `MediaRecorder` handles late frames on its own, and
     * stops faster while some still come.
     */
    val needsQuietCamera: Boolean get() = true

    /** Starts encoding. Called once, from the capture session callback. */
    fun start()

    /** Pauses encoding (gapless where the engine supports it). */
    fun pause()

    /** Resumes encoding after [pause]. */
    fun resume()

    /** What went wrong after the start, or null. Read it after the stop. */
    val failure: String? get() = null

    /**
     * Stops encoding and releases every resource. Returns true when a
     * playable file was finalized; false means the output is junk and
     * must not be announced via videoFileReady.
     */
    fun stopAndRelease(): Boolean

    /**
     * Tears down without finalizing (start aborted / error paths). The
     * output file is the caller's to delete.
     */
    fun abandonAndRelease()
}

/**
 * The production engine: wraps an already-configured (prepared)
 * [MediaRecorder]. Configuration - sources, encoders, listeners,
 * prepare() - stays with the session, which knows the session-specific
 * wiring; this wrapper only owns the lifecycle.
 */
internal class MediaRecorderEngine(
    private val recorder: MediaRecorder,
) : RecordingEngine {

    override val surface: Surface get() = recorder.surface

    override val needsQuietCamera: Boolean get() = false

    override fun start() = recorder.start()

    override fun pause() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) recorder.pause()
    }

    override fun resume() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) recorder.resume()
    }

    override fun stopAndRelease(): Boolean {
        val stopped = try {
            recorder.stop()
            true
        } catch (_: Exception) {
            // stop() throws when no data was recorded - the file is junk.
            false
        }
        recorder.reset()
        recorder.release()
        return stopped
    }

    override fun abandonAndRelease() {
        recorder.reset()
        recorder.release()
    }
}
