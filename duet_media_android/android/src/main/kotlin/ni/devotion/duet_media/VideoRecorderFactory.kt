package ni.devotion.duet_media

import android.annotation.SuppressLint
import android.content.Context
import android.media.MediaRecorder
import android.os.Build
import android.util.Size
import java.io.File

/**
 * What a recording should look like.
 *
 * @param fps the rate the sensor delivers. The file must declare the same one:
 *   60 frames a second declared as 30 play at half speed.
 * @param timelapseSpeed how many times faster the video plays, or null
 */
internal class VideoSpec(
    val file: File,
    val size: Size,
    val bitrate: Int,
    val fps: Double,
    val orientation: Int,
    val recordAudio: Boolean,
    val codec: String? = null,
    val timelapseSpeed: Double? = null,
)

/** The bitrate to encode with: the [requested] one, never below a usable floor. */
internal fun videoBitrate(requested: Long?, default: Int): Int =
    requested?.coerceIn(MIN_VIDEO_BITRATE, Int.MAX_VALUE.toLong())?.toInt() ?: default

private const val MIN_VIDEO_BITRATE = 100_000L
private const val AUDIO_BITRATE = 128_000
private const val AUDIO_SAMPLE_RATE = 44_100

/**
 * Builds a [MediaRecorder] for [spec] that is ready to start. It is released
 * again when the device refuses the settings.
 *
 * @param onEvent receives an error code and a message
 * @param onLimit called when the recorder stopped writing by itself, so the
 *   recording can be ended in the normal way
 */
@SuppressLint("MissingPermission")
internal fun preparedMediaRecorder(
    context: Context,
    spec: VideoSpec,
    onEvent: (code: String, message: String) -> Unit,
    onLimit: () -> Unit,
): MediaRecorder {
    val recorder = newMediaRecorder(context)
    try {
        recorder.configure(spec)
        recorder.setOnErrorListener { _, what, extra ->
            onEvent("recording_error", "MediaRecorder error (what=$what, extra=$extra)")
        }
        recorder.setOnInfoListener { _, what, extra ->
            when (what) {
                MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED,
                MediaRecorder.MEDIA_RECORDER_INFO_MAX_FILESIZE_REACHED -> onLimit()
                else -> onEvent("recording_info", "MediaRecorder info (what=$what, extra=$extra)")
            }
        }
        recorder.prepare()
    } catch (e: Exception) {
        recorder.release()
        throw e
    }
    return recorder
}

private fun newMediaRecorder(context: Context): MediaRecorder {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) return MediaRecorder(context)
    @Suppress("DEPRECATION")
    return MediaRecorder()
}

/** The order of these calls is part of the [MediaRecorder] contract. */
private fun MediaRecorder.configure(spec: VideoSpec) {
    if (spec.recordAudio) setAudioSource(MediaRecorder.AudioSource.MIC)
    setVideoSource(MediaRecorder.VideoSource.SURFACE)
    setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
    setOutputFile(spec.file.absolutePath)
    setVideoEncodingBitRate(spec.bitrate)
    setVideoFrameRate(spec.fps.toInt())
    spec.timelapseSpeed?.let { setCaptureRate(spec.fps / it) }
    setVideoSize(spec.size.width, spec.size.height)
    setVideoEncoder(videoEncoderFor(spec.codec))
    if (spec.recordAudio) {
        setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
        setAudioEncodingBitRate(AUDIO_BITRATE)
        setAudioSamplingRate(AUDIO_SAMPLE_RATE)
    }
    setOrientationHint(spec.orientation)
}
