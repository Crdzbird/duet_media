package ni.devotion.duet_media

import android.graphics.ImageFormat
import android.hardware.camera2.CameraCharacteristics
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Surface

/**
 * The one YUV_420_888 reader of a camera, shared by frame analysis and the
 * live frame stream, each gated on its own per frame.
 *
 * Camera2 sessions here already carry preview, recorder and still-JPEG
 * outputs, so a second YUV output for the live stream would exceed what most
 * devices can configure while recording. Instead the reader is sized for the
 * bigger of the two consumers and each consumer takes its own view of it:
 *
 *  - Analysis always sees [analysisSize] (long edge 320, the size it had
 *    before live frames were configurable). When the reader is exactly that
 *    size the planes are bulk-copied as before; when it is bigger, the
 *    camera thread samples whole source rows down into analysis-size
 *    planes (about 0.5 ms against 0.2 ms for the copy on the emulator, see
 *    baselines/live-frame-size.md). The analyzer's own cost does not grow
 *    with the live size.
 *  - The streamer takes the [Image] itself and does all of its sampling and
 *    encoding on its own thread ([FrameStreamer.offer]).
 *
 * The listener runs on [handler]. [close] runs there too, so a reader is
 * never closed under a listener that is still reading it.
 */
class YuvFramePipeline(
    val size: PixelSize,
    private val handler: Handler,
    private val analyzer: () -> FrameAnalyzer?,
    private val streamer: () -> FrameStreamer?,
) {
    private val reader = ImageReader.newInstance(
        size.width, size.height, ImageFormat.YUV_420_888, MAX_IMAGES,
    )

    /** Size of the frames the analyzer receives. */
    val analysisSize = LiveFrameGeometry.analysisSize(size)

    /** The reader's surface, for session configuration. */
    val surface: Surface = reader.surface

    /** Camera-thread confined analysis buffers, grown on demand. */
    private val sampler = YuvSampler()
    private var yBytes = ByteArray(0)
    private var uBytes = ByteArray(0)
    private var vBytes = ByteArray(0)

    @Volatile
    private var closed = false

    @Volatile
    private var retired = false

    /** Camera-thread cost, logged every [LOG_INTERVAL_MS] under [TAG]. */
    private val analysisCost = CostMeter()
    private val handoffCost = CostMeter()
    private var lastLogMs = SystemClock.elapsedRealtime()

    init {
        reader.setOnImageAvailableListener({ onImage(it) }, handler)
    }

    /**
     * Stops feeding the analyzer and the streamer but keeps draining the
     * reader, so a capture session that still targets [surface] is not
     * starved while its replacement configures. Follow with [close] once no
     * session targets the surface.
     */
    fun retire() {
        retired = true
    }

    /**
     * Drops the streamer's held images and closes the reader, on [handler].
     * Safe from any thread; the session must already have stopped targeting
     * [surface] (it rebuilds without it).
     */
    fun close() {
        closed = true
        if (Looper.myLooper() == handler.looper) {
            closeNow()
            return
        }
        if (!handler.post { closeNow() }) closeNow()
    }

    private fun closeNow() {
        streamer()?.releaseImages()
        reader.close()
    }

    private fun onImage(imageReader: ImageReader) {
        if (closed) return
        val image = try {
            imageReader.acquireLatestImage()
        } catch (_: RuntimeException) {
            null
        } ?: return
        if (retired) {
            image.close()
            return
        }
        var handedOff = false
        try {
            val analysis = analyzer()
            if (analysis != null && analysis.shouldAnalyze()) {
                val start = System.nanoTime()
                analyze(analysis, image)
                analysisCost.add(System.nanoTime() - start)
            }
            val stream = streamer()
            if (stream != null && stream.shouldStream()) {
                val start = System.nanoTime()
                handedOff = stream.offer(image)
                handoffCost.add(System.nanoTime() - start)
            }
        } finally {
            if (!handedOff) image.close()
        }
        logCost()
    }

    private fun logCost() {
        val now = SystemClock.elapsedRealtime()
        if (now - lastLogMs < LOG_INTERVAL_MS) return
        lastLogMs = now
        Log.d(
            TAG,
            "reader ${size.width}x${size.height} camera thread: " +
                "analysis ${analysisCost.report()} (to ${analysisSize.width}x${analysisSize.height}), " +
                "stream handoff ${handoffCost.report()}",
        )
    }

    private fun analyze(analysis: FrameAnalyzer, image: Image) {
        if (analysisSize.width == image.width && analysisSize.height == image.height) {
            copyPlanes(analysis, image)
            return
        }
        val w = analysisSize.width
        val h = analysisSize.height
        val lumaSize = w * h
        val chromaSize = (w / 2) * (h / 2)
        if (yBytes.size < lumaSize) yBytes = ByteArray(lumaSize)
        if (uBytes.size < chromaSize) uBytes = ByteArray(chromaSize)
        if (vBytes.size < chromaSize) vBytes = ByteArray(chromaSize)
        val crop = PixelRect(0, 0, image.width and 1.inv(), image.height and 1.inv())
        try {
            sampler.toI420(YuvPlanes.of(image), crop, w, h, yBytes, uBytes, vBytes)
        } catch (e: RuntimeException) {
            Log.w(TAG, "analysis frame skipped: ${e.message}")
            return
        }
        analysis.analyzeYuvFrame(yBytes, uBytes, vBytes, w, h, w, w / 2, 1)
    }

    private fun copyPlanes(analysis: FrameAnalyzer, image: Image) {
        val planes = image.planes
        val y = planes[0].buffer
        val u = planes[1].buffer
        val v = planes[2].buffer
        if (yBytes.size < y.remaining()) yBytes = ByteArray(y.remaining())
        if (uBytes.size < u.remaining()) uBytes = ByteArray(u.remaining())
        if (vBytes.size < v.remaining()) vBytes = ByteArray(v.remaining())
        y.get(yBytes, 0, y.remaining())
        u.get(uBytes, 0, u.remaining())
        v.get(vBytes, 0, v.remaining())
        analysis.analyzeYuvFrame(
            yBytes, uBytes, vBytes,
            image.width, image.height,
            planes[0].rowStride, planes[1].rowStride, planes[1].pixelStride,
        )
    }

    companion object {
        /** Log tag for the per-thread cost lines. */
        const val TAG = "DuetLiveFrame"

        /** How often the cost lines are logged. */
        const val LOG_INTERVAL_MS = 5_000L

        /**
         * Two for the streamer (one waiting, one being sampled) and two for
         * [ImageReader.acquireLatestImage], which holds one while it looks
         * for a newer one.
         */
        const val MAX_IMAGES = 4

        /** Largest live source long edge on any session. */
        private const val MAX_SOURCE_LONG_EDGE = 1920

        /** Largest live source short edge: keeps it a preview-class stream. */
        private const val MAX_SOURCE_SHORT_EDGE = 1080

        /**
         * The reader size for a camera: the original 320x240 when no live
         * request is active, else the YUV output closest to [request] in the
         * sensor's own ratio. [sessionSize] is the camera's preview/record
         * resolution; the source never exceeds its long edge (at least 640)
         * and, when [dual], never exceeds its area, so the session keeps a
         * stream combination the device supports.
         */
        fun sourceSizeFor(
            characteristics: CameraCharacteristics,
            request: LiveFrameRequest?,
            sessionSize: PixelSize,
            dual: Boolean,
        ): PixelSize {
            if (request == null) return LiveFrameGeometry.LEGACY_SOURCE
            val map = characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            val candidates = map?.getOutputSizes(ImageFormat.YUV_420_888)
                ?.map { PixelSize(it.width, it.height) }
                .orEmpty()
            val active = characteristics.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
            val sensorAspect = active?.let { it.width().toDouble() / it.height() } ?: (4.0 / 3.0)
            val longLimit = minOf(MAX_SOURCE_LONG_EDGE, maxOf(640, sessionSize.longEdge))
            return LiveFrameGeometry.chooseSource(candidates, sensorAspect, request) {
                it.longEdge <= longLimit &&
                    minOf(it.width, it.height) <= MAX_SOURCE_SHORT_EDGE &&
                    (!dual || it.area <= maxOf(sessionSize.area, LiveFrameGeometry.LEGACY_SOURCE.area))
            }
        }
    }
}
