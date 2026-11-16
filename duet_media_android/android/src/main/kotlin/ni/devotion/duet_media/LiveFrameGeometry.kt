package ni.devotion.duet_media

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A size in pixels, in sensor orientation. */
data class PixelSize(val width: Int, val height: Int) {
    val area: Long get() = width.toLong() * height
    val longEdge: Int get() = max(width, height)
    val aspect: Double get() = width.toDouble() / height
}

/** A rectangle in source pixels. */
data class PixelRect(val x: Int, val y: Int, val width: Int, val height: Int)

/**
 * How one live frame is cut from a camera output: the centred [crop] of
 * [source] and the [output] size it is scaled to.
 */
data class LiveFramePlan(val source: PixelSize, val crop: PixelRect, val output: PixelSize)

/**
 * A live frame request, decoded from [ApiLiveFrameConfig]. A null
 * [aspectRatio] keeps the source's own ratio; null bounds take the whole
 * crop.
 */
data class LiveFrameRequest(
    val longEdge: Int?,
    val maxWidth: Int?,
    val maxHeight: Int?,
    val aspectRatio: Double?,
) {
    companion object {
        /** Decodes [config], dropping values that cannot describe a frame. */
        fun from(config: ApiLiveFrameConfig): LiveFrameRequest = LiveFrameRequest(
            longEdge = config.longEdge?.toInt()?.takeIf { it >= 2 },
            maxWidth = config.maxWidth?.toInt()?.takeIf { it >= 2 },
            maxHeight = config.maxHeight?.toInt()?.takeIf { it >= 2 },
            aspectRatio = config.aspectRatio?.takeIf { it.isFinite() && it > 0.0 },
        )
    }
}

/**
 * Pure size arithmetic for the live frame stream: which camera output to
 * read, how to crop it and what size to deliver. Kept free of Android
 * types so it runs in JVM unit tests.
 */
object LiveFrameGeometry {
    /** The analysis reader size used before live frames were configurable. */
    val LEGACY_SOURCE = PixelSize(320, 240)

    /** Long edge of the frames handed to the analyzer. */
    const val ANALYSIS_LONG_EDGE = 320

    private const val ASPECT_TOLERANCE = 0.02

    /** Delivered areas within this fraction of the best count as equal. */
    private const val NEAR_BEST = 0.98

    /**
     * The crop and output for one [source]. The crop is the largest centred
     * rectangle with the requested ratio; the output is that crop scaled
     * down to the bound, never up. Every dimension is even, so the 2x2
     * chroma of YUV_420 stays aligned.
     */
    fun plan(source: PixelSize, request: LiveFrameRequest): LiveFramePlan {
        val ratio = request.aspectRatio ?: source.aspect
        val crop = centredCrop(source, ratio)
        val scale = min(1.0, boundScale(crop, request))
        val output = PixelSize(
            even((crop.width * scale).roundToInt()),
            even((crop.height * scale).roundToInt()),
        )
        return LiveFramePlan(source, crop, output)
    }

    /**
     * The plan the stream used before live frames were configurable: the
     * smallest integer factor that brings the long side under [maxWidth],
     * no crop.
     */
    fun legacyPlan(source: PixelSize, maxWidth: Int): LiveFramePlan {
        val cap = max(2, maxWidth)
        val factor = max(1, (source.longEdge + cap - 1) / cap)
        val output = PixelSize(
            max(2, (source.width / factor) and 1.inv()),
            max(2, (source.height / factor) and 1.inv()),
        )
        val crop = PixelRect(0, 0, output.width * factor, output.height * factor)
        return LiveFramePlan(source, crop, output)
    }

    /**
     * The camera output to read for [request], among [candidates] that fit
     * [limit].
     *
     * With the sensor ratio requested (no [LiveFrameRequest.aspectRatio]),
     * only outputs in [sensorAspect] count: the smallest whose frame
     * covers the bound, else the largest. With a ratio, the output that
     * delivers the biggest frame wins; among outputs that deliver about
     * the same, one in the sensor's ratio is preferred (the crop happens in
     * software, so analysis keeps its field of view), then the smallest.
     */
    fun chooseSource(
        candidates: List<PixelSize>,
        sensorAspect: Double,
        request: LiveFrameRequest,
        limit: (PixelSize) -> Boolean,
    ): PixelSize {
        val fitting = candidates.filter(limit)
        if (fitting.isEmpty()) return LEGACY_SOURCE
        val sensorRatio: (PixelSize) -> Boolean = { abs(it.aspect - sensorAspect) <= ASPECT_TOLERANCE }
        if (request.aspectRatio == null) {
            val pool = fitting.filter(sensorRatio).ifEmpty { fitting }.sortedBy { it.area }
            return pool.firstOrNull { covers(it, request) } ?: pool.last()
        }
        val delivered = fitting.associateWith { plan(it, request).output.area }
        val best = delivered.values.max()
        return fitting
            .filter { delivered.getValue(it) >= best * NEAR_BEST }
            .sortedWith(compareBy({ !sensorRatio(it) }, { it.area }))
            .first()
    }

    /** The analyzer's frame size for a reader of [source]: long edge 320. */
    fun analysisSize(source: PixelSize): PixelSize {
        if (source.longEdge <= ANALYSIS_LONG_EDGE) return source
        val scale = ANALYSIS_LONG_EDGE.toDouble() / source.longEdge
        return PixelSize(
            even((source.width * scale).roundToInt()),
            even((source.height * scale).roundToInt()),
        )
    }

    private fun covers(source: PixelSize, request: LiveFrameRequest): Boolean {
        val ratio = request.aspectRatio ?: source.aspect
        return boundScale(centredCrop(source, ratio), request) <= 1.0 + 1e-9
    }

    private fun centredCrop(source: PixelSize, ratio: Double): PixelRect {
        val wide = source.aspect > ratio
        val width = if (wide) even((source.height * ratio).roundToInt()) else even(source.width)
        val height = if (wide) even(source.height) else even((source.width / ratio).roundToInt())
        val w = min(width, even(source.width))
        val h = min(height, even(source.height))
        return PixelRect(((source.width - w) / 2) and 1.inv(), ((source.height - h) / 2) and 1.inv(), w, h)
    }

    /**
     * Scale that brings [crop] to the request's bound: above 1 when the crop
     * is smaller than the bound, [Double.MAX_VALUE] when nothing bounds it.
     */
    private fun boundScale(crop: PixelRect, request: LiveFrameRequest): Double {
        var scale = Double.MAX_VALUE
        request.longEdge?.let { scale = min(scale, it.toDouble() / max(crop.width, crop.height)) }
        val boxW = request.maxWidth
        val boxH = request.maxHeight
        if (boxW != null && boxH != null) {
            scale = min(scale, min(boxW.toDouble() / crop.width, boxH.toDouble() / crop.height))
        }
        return scale
    }

    private fun even(value: Int): Int = max(2, value and 1.inv())
}
