package ni.devotion.duet_media

import android.hardware.camera2.CameraCharacteristics
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaRecorder
import android.util.Size

/**
 * The size a session on [camera] can show and record when the app asks for
 * [requested]. A size the camera or the encoder refuses would open a preview
 * that fails as soon as a recording starts.
 */
internal fun recordingSizeFor(camera: CameraProfile, requested: Size): Size = try {
    val sizes = camera.characteristics()
        .get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        ?.getOutputSizes(MediaRecorder::class.java)
        .orEmpty()
        .map { PixelSize(it.width, it.height) }
        .filter(VideoEncoders::accept)
    val chosen = closestSize(PixelSize(requested.width, requested.height), sizes)
    Size(chosen.width, chosen.height)
} catch (_: Exception) {
    requested
}

/**
 * The best of [sizes] for [requested]: the size itself, then the next smaller
 * preset, then the largest that fits, then the smallest of all. Without any
 * sizes to choose from it stays [requested].
 */
internal fun closestSize(requested: PixelSize, sizes: List<PixelSize>): PixelSize =
    generateSequence(requested, ::nextSmaller).firstOrNull { it in sizes }
        ?: sizes.filter { it.width <= requested.width && it.height <= requested.height }
            .maxByOrNull { it.area }
        ?: sizes.minByOrNull { it.area }
        ?: requested

/** What the H.264 encoders of this device can encode. */
internal object VideoEncoders {
    private val capabilities: List<MediaCodecInfo.VideoCapabilities> by lazy {
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            .filter { it.isEncoder && MediaFormat.MIMETYPE_VIDEO_AVC in it.supportedTypes }
            .mapNotNull {
                it.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC).videoCapabilities
            }
    }

    /** Whether one can encode [size]. A device that lists no encoder accepts all. */
    fun accept(size: PixelSize): Boolean =
        capabilities.isEmpty() || capabilities.any { it.accepts(size) }

    /**
     * Rounds [size] up to what the encoder works in. Some only list 1920x1088,
     * and still record 1920x1080.
     */
    private fun MediaCodecInfo.VideoCapabilities.accepts(size: PixelSize): Boolean =
        isSizeSupported(
            roundUp(size.width, widthAlignment),
            roundUp(size.height, heightAlignment),
        )
}

/** The smallest multiple of [step] that is not below [value]. */
internal fun roundUp(value: Int, step: Int): Int = (value + step - 1) / step * step
