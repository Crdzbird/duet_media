package ni.devotion.duet_media

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.Image
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import java.io.ByteArrayOutputStream
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

/**
 * Paces, crops, scales and JPEG-encodes YUV_420_888 camera images, emitting
 * them to Dart via [DuetMediaFlutterApi.onStreamFrame].
 *
 * Fed by [YuvFramePipeline], the shared YUV reader of one camera. The camera
 * thread calls [shouldStream] (a cheap pacing gate) and then [offer], which
 * only parks the [Image] in a 1-deep slot and posts the encode thread. All
 * pixel work runs on the encode thread: it samples the parked image straight
 * from the plane buffers into an NV21 frame of the planned size, closes the
 * image, then encodes. So a bigger live frame costs the encode thread, never
 * the camera thread that also runs frame analysis.
 *
 * Latest wins: an image still waiting in the slot when a newer one is offered
 * is closed and counted in [droppedFrames], never queued. At most two images
 * are held from the reader (one waiting, one being sampled), which
 * [YuvFramePipeline.MAX_IMAGES] leaves room for.
 *
 * Without live settings the stream keeps its original output: the smallest
 * integer subsample of the 320x240 analysis reader whose long side fits
 * `maxWidth`. With them, [LiveFrameGeometry.plan] decides the crop and size.
 *
 * Image lifetime: the reader closes its acquired images when it is closed.
 * [releaseImages] (called before every reader close) drops the waiting image
 * and waits for an image being sampled, and bumps a generation so a popped
 * image from the old reader is discarded instead of read.
 *
 * Detection-triggered streams auto-stop [durationMs] after the last
 * triggering detection; [extend] reschedules that window on [timerHandler].
 * A streamer is single-use: [stop] and the auto-stop shut the encode thread
 * down, and the sessions build a fresh streamer for the next stream.
 */
class FrameStreamer(
    private val flutterApi: DuetMediaFlutterApi,
    private val cameraId: String,
    /** The clockwise turn that makes the current frame upright. */
    private val uprightRotation: () -> Int,
    private val timerHandler: Handler,
    private val onAutoStop: () -> Unit,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val encodeThread = HandlerThread("StreamEncode-$cameraId").apply { start() }
    private val encodeHandler = Handler(encodeThread.looper)

    /** Encode-thread confined. */
    private val jpegStream = ByteArrayOutputStream()
    private val sampler = YuvSampler()
    private var nv21 = ByteArray(0)

    /** Guards [pendingImage], [pendingGeneration] and [released]. */
    private val slotLock = Any()
    private var pendingImage: Image? = null
    private var pendingGeneration = 0
    private var released = false

    /** Held while an image is sampled; [generation] changes only under it. */
    private val samplingLock = Any()
    private var generation = 0

    private val dropped = AtomicLong()

    /** Frames sent to Dart that its listeners have not handled yet. */
    private val unanswered = AtomicInteger()

    /** Encode-thread cost, logged every [YuvFramePipeline.LOG_INTERVAL_MS]. */
    private val sampleCost = CostMeter()
    private val encodeCost = CostMeter()
    private var lastLogMs = SystemClock.elapsedRealtime()

    @Volatile
    var isStreaming = false
        private set

    @Volatile
    private var settings = StreamSettings.from(null)

    @Volatile
    private var durationMs: Long? = null

    @Volatile
    private var lastFrameMs = 0L

    /**
     * Thermal degradation: multiplies the pacing interval so a hot
     * device streams fewer frames (2 = half the configured fps).
     */
    @Volatile
    var thermalIntervalMultiplier = 1L

    /** The live request in effect, or null for the original 320x240 stream. */
    val liveRequest: LiveFrameRequest?
        get() = settings.live

    private val autoStopRunnable = Runnable {
        if (!isStreaming) return@Runnable
        isStreaming = false
        shutdown()
        onAutoStop()
    }

    /**
     * Starts (or reconfigures) streaming. Null [config] fields fall back to
     * the documented defaults. [defaultDurationMs] applies only when no
     * [config] was supplied at all; an explicit config with a null duration
     * streams until [stop]. No-op on a stopped (single-use) streamer.
     */
    fun start(config: ApiStreamConfig?, defaultDurationMs: Long?) {
        synchronized(slotLock) { if (released) return }
        settings = StreamSettings.from(config)
        durationMs = if (config != null) config.durationMs else defaultDurationMs
        lastFrameMs = 0L
        isStreaming = true
        scheduleAutoStop()
    }

    /** Extends the auto-stop window (each debounced re-detection). */
    fun extend() {
        if (!isStreaming) return
        scheduleAutoStop()
    }

    /** Stops streaming, cancels the auto-stop and shuts the encoder down. */
    fun stop() {
        isStreaming = false
        timerHandler.removeCallbacks(autoStopRunnable)
        shutdown()
    }

    /**
     * Cheap per-frame gate, called on the camera thread before [offer]:
     * true when the configured fps (times the thermal multiplier) allows
     * another frame. False as well while Dart is still busy with
     * [MAX_UNANSWERED] frames, so a slow app drops frames instead of
     * collecting them in memory.
     */
    fun shouldStream(): Boolean {
        if (!isStreaming) return false
        val now = SystemClock.elapsedRealtime()
        if (now - lastFrameMs < settings.frameIntervalMs * thermalIntervalMultiplier) {
            return false
        }
        lastFrameMs = now
        if (unanswered.get() >= MAX_UNANSWERED) {
            dropped.incrementAndGet()
            return false
        }
        return true
    }

    /**
     * Takes [image] for encoding. Returns true when the streamer now owns it
     * (it closes it), false when the caller must close it. A frame still
     * waiting from before is dropped and closed.
     */
    fun offer(image: Image): Boolean {
        synchronized(slotLock) {
            if (released) return false
            pendingImage?.let {
                dropped.incrementAndGet()
                it.close()
            }
            pendingImage = image
            pendingGeneration = generation
        }
        encodeHandler.post(encodeRunnable)
        return true
    }

    /**
     * Drops the waiting image and waits for any image being sampled. Call on
     * the thread that is about to close the reader, before closing it.
     */
    fun releaseImages() {
        synchronized(samplingLock) {
            synchronized(slotLock) {
                pendingImage?.close()
                pendingImage = null
                generation++
            }
        }
    }

    private fun shutdown() {
        synchronized(samplingLock) {
            synchronized(slotLock) {
                if (released) return
                released = true
                pendingImage?.close()
                pendingImage = null
                generation++
            }
        }
        encodeThread.quitSafely()
    }

    private val encodeRunnable = Runnable {
        val image: Image
        val imageGeneration: Int
        synchronized(slotLock) {
            image = pendingImage ?: return@Runnable
            pendingImage = null
            imageGeneration = pendingGeneration
        }
        val current = settings
        val plan = synchronized(samplingLock) {
            if (imageGeneration != generation || !isStreaming) {
                image.close()
                return@Runnable
            }
            try {
                val start = System.nanoTime()
                sample(image, current).also { sampleCost.add(System.nanoTime() - start) }
            } catch (e: RuntimeException) {
                Log.w(TAG, "stream frame skipped: ${e.message}")
                null
            } finally {
                image.close()
            }
        } ?: return@Runnable
        encodeAndEmit(plan, current.jpegQuality)
    }

    private fun sample(image: Image, current: StreamSettings): LiveFramePlan {
        val source = PixelSize(image.width, image.height)
        val plan = current.live?.let { LiveFrameGeometry.plan(source, it) }
            ?: LiveFrameGeometry.legacyPlan(source, current.maxWidth)
        val needed = plan.output.width * plan.output.height * 3 / 2
        if (nv21.size < needed) nv21 = ByteArray(needed)
        sampler.toNv21(YuvPlanes.of(image), plan.crop, plan.output.width, plan.output.height, nv21)
        return plan
    }

    private fun encodeAndEmit(plan: LiveFramePlan, quality: Int) {
        if (!isStreaming) return
        val width = plan.output.width
        val height = plan.output.height
        val start = System.nanoTime()
        jpegStream.reset()
        YuvImage(nv21, ImageFormat.NV21, width, height, null)
            .compressToJpeg(Rect(0, 0, width, height), quality, jpegStream)
        encodeCost.add(System.nanoTime() - start)
        logCost(plan)
        val frame = ApiStreamFrame(
            jpegBytes = jpegStream.toByteArray(),
            width = width.toLong(),
            height = height.toLong(),
            rotationDegrees = uprightRotation().toLong(),
            cameraId = cameraId,
            timestampMs = System.currentTimeMillis(),
            sourceWidth = plan.source.width.toLong(),
            sourceHeight = plan.source.height.toLong(),
            droppedFrames = dropped.get(),
        )
        unanswered.incrementAndGet()
        mainHandler.post {
            flutterApi.onStreamFrame(frame) { r ->
                unanswered.decrementAndGet()
                if (r.isFailure) Log.w(TAG, "emit failed: ${r.exceptionOrNull()}")
            }
        }
    }

    private fun logCost(plan: LiveFramePlan) {
        val now = SystemClock.elapsedRealtime()
        if (now - lastLogMs < YuvFramePipeline.LOG_INTERVAL_MS) return
        lastLogMs = now
        Log.d(
            YuvFramePipeline.TAG,
            "stream ${plan.output.width}x${plan.output.height} from " +
                "${plan.source.width}x${plan.source.height} encode thread: " +
                "sample ${sampleCost.report()}, jpeg ${encodeCost.report()}, " +
                "dropped ${dropped.get()}",
        )
    }

    private fun scheduleAutoStop() {
        timerHandler.removeCallbacks(autoStopRunnable)
        durationMs?.let { timerHandler.postDelayed(autoStopRunnable, it) }
    }

    /** One immutable snapshot of the stream parameters. */
    private data class StreamSettings(
        val frameIntervalMs: Long,
        val jpegQuality: Int,
        val maxWidth: Int,
        val live: LiveFrameRequest?,
    ) {
        companion object {
            fun from(config: ApiStreamConfig?): StreamSettings {
                val fps = (config?.fps ?: DEFAULT_FPS).coerceAtLeast(1L)
                val quality = config?.live?.jpegQuality ?: config?.jpegQuality ?: DEFAULT_JPEG_QUALITY
                return StreamSettings(
                    frameIntervalMs = 1000L / fps,
                    jpegQuality = quality.toInt().coerceIn(1, 100),
                    maxWidth = (config?.maxWidth ?: DEFAULT_MAX_WIDTH).toInt().coerceAtLeast(2),
                    live = config?.live?.let(LiveFrameRequest::from),
                )
            }
        }
    }

    companion object {
        private const val TAG = "DuetStream"
        private const val DEFAULT_FPS = 5L
        private const val DEFAULT_JPEG_QUALITY = 70L
        private const val DEFAULT_MAX_WIDTH = 640L
        private const val MAX_UNANSWERED = 2

        /** Auto-stop window for detection-triggered streams (default 10s). */
        const val DETECTION_STREAM_DURATION_MS = 10_000L
    }
}
