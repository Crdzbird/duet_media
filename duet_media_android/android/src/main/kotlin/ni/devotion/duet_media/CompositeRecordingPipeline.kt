package ni.devotion.duet_media

import android.view.Surface

/**
 * Composited dual recording pipeline (Android stage):
 * one [MediaCodecRecorder] encoder fed by a [GlComposer] that renders
 * both camera streams into the encoder's input surface.
 *
 * The dual session records by adding [primarySurface] and
 * [secondarySurface] to its two capture sessions - exactly where the two
 * MediaRecorder surfaces would go - and driving the lifecycle below.
 * The encoder starts at construction (frames only flow once the
 * recording capture sessions are configured, so nothing is written
 * early; the muxer starts on the first encoded frame either way).
 *
 * Composited recordings use the MediaCodec engine whole: the microphone
 * on its own track, and gapless pause via the same pts machinery.
 *
 * All methods run on the dual session's primary thread.
 */
internal class CompositeRecordingPipeline(
    outputPath: String,
    canvasWidth: Int,
    canvasHeight: Int,
    mainCameraWidth: Int,
    mainCameraHeight: Int,
    insetCameraWidth: Int,
    insetCameraHeight: Int,
    bitrate: Int,
    videoCodec: String?,
    orientationHintDegrees: Int,
    timelapseSpeed: Double?,
    layout: String,
    pipPosition: String,
    pipFraction: Float,
    insetRelativeRotationDegrees: Int,
    /**
     * Frame rate declared on the encoder. The composited clock is
     * driven by the MAIN camera's frames, so this is that camera's rate.
     */
    frameRate: Int = 30,
    /** Records the microphone into the file; ignored for a timelapse. */
    recordAudio: Boolean = false,
) {

    private val recorder = MediaCodecRecorder(
        outputPath = outputPath,
        width = canvasWidth,
        height = canvasHeight,
        bitrate = bitrate,
        videoCodec = videoCodec,
        orientationHintDegrees = orientationHintDegrees,
        timelapseSpeed = timelapseSpeed,
        frameRate = frameRate,
        recordAudio = recordAudio,
    )

    private val composer: GlComposer

    init {
        try {
            recorder.start()
            composer = GlComposer(
                encoderSurface = recorder.surface,
                canvasWidth = canvasWidth,
                canvasHeight = canvasHeight,
                mainCameraWidth = mainCameraWidth,
                mainCameraHeight = mainCameraHeight,
                insetCameraWidth = insetCameraWidth,
                insetCameraHeight = insetCameraHeight,
                layout = layout,
                pipPosition = pipPosition,
                pipFraction = pipFraction,
                insetRelativeRotationDegrees = insetRelativeRotationDegrees,
            )
        } catch (e: Exception) {
            recorder.abandonAndRelease()
            throw e
        }
    }

    /** Recording target for the MAIN camera. */
    val primarySurface: Surface get() = composer.primarySurface

    /** Recording target for the INSET camera. */
    val secondarySurface: Surface get() = composer.secondarySurface

    /** See [RecordingEngine.failure]. */
    val failure: String? get() = recorder.failure

    /** Pauses encoding gaplessly (frames dropped at the muxer). */
    fun pause() = recorder.pause()

    /** Resumes after [pause]. */
    fun resume() = recorder.resume()

    /**
     * Stops compositing and finalizes the file. Returns true when a
     * playable file was written. The composer is released FIRST so the
     * encoder surface is no longer written while the codec drains EOS.
     */
    fun stopAndRelease(): Boolean {
        composer.release()
        return recorder.stopAndRelease()
    }

    /** Tears down without finalizing (abort/error paths). */
    fun abandonAndRelease() {
        composer.release()
        recorder.abandonAndRelease()
    }
}
