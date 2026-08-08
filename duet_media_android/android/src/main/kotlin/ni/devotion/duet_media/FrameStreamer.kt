package ni.devotion.duet_media

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import java.io.ByteArrayOutputStream

/**
 * Paces, downscales, and JPEG-encodes YUV_420_888 frames, emitting them to
 * Dart via [DuetMediaFlutterApi.onStreamFrame].
 *
 * Consumes the same low-resolution analysis frames as [FrameAnalyzer]: the
 * session calls [shouldStream] (cheap gate, *before* copying plane data) and
 * then [streamYuvFrame] from the camera callback thread. The camera thread
 * only packs the planes into a reused NV21 staging buffer; conversion output
 * is handed to a dedicated per-streamer encode thread through a 1-deep
 * latest-wins slot, so JPEG encoding never blocks the thread that also
 * services Camera2 callbacks and timers. Only the FlutterApi call is posted
 * to the main thread.
 *
 * Buffer ownership (at most three NV21 buffers ever exist, reused forever):
 *  - [stagingNv21]  — camera-thread-confined; the buffer [streamYuvFrame] is
 *    currently filling. Never touched by any other thread.
 *  - [pendingNv21]  — the handoff slot, guarded by [frameLock] together with
 *    [pendingWidth]/[pendingHeight]/[spareNv21]/[released]. Holds the latest
 *    packed frame awaiting encode; overwritten (older frame dropped, its
 *    buffer recycled to staging) when the encoder is busy.
 *  - the encoder's local — popped from the slot on the encode thread,
 *    returned to [spareNv21] after the encode so the camera thread can stage
 *    into it next.
 *
 * Detection-triggered streams auto-stop [durationMs] after the last
 * triggering detection; [extend] reschedules that window (cancel +
 * re-postDelayed on [timerHandler], the camera thread handler, so the timer
 * never races the frame path). A null duration streams until [stop].
 *
 * A streamer is single-use: [stop] and the auto-stop both shut the encode
 * thread down and release the handoff buffers, so a stopped streamer must be
 * discarded — the sessions null their reference on every stop path and build
 * a fresh streamer for the next stream.
 */
class FrameStreamer(
    private val flutterApi: DuetMediaFlutterApi,
    private val cameraId: String,
    private val rotationDegrees: Long,
    private val timerHandler: Handler,
    private val onAutoStop: () -> Unit,
) {
    private val mainHandler = Handler(Looper.getMainLooper())

    // Dedicated encode thread: NV21 -> JPEG runs here, off the camera
    // callback thread. Quit (safely: queued encodes still drain) by
    // [shutdown] on stop/auto-stop.
    private val encodeThread = HandlerThread("StreamEncode-$cameraId").apply { start() }
    private val encodeHandler = Handler(encodeThread.looper)

    // JPEG output stream, encode-thread-confined and reused across encodes
    // (reset() keeps its grown backing array instead of reallocating).
    private val jpegStream = ByteArrayOutputStream()

    // NV21 staging buffer the camera thread packs into before swapping it
    // into the pending slot. Camera-thread-confined (the reader listener's
    // delivery thread); grow-only. Dropped with the streamer object — the
    // sessions null their reference on every stop path.
    private var stagingNv21: ByteArray? = null

    // Handoff state shared between the camera thread (producer) and the
    // encode thread (consumer). ALL five fields below are guarded by
    // [frameLock]; nothing else may touch them.
    private val frameLock = Any()
    private var pendingNv21: ByteArray? = null
    private var pendingWidth = 0
    private var pendingHeight = 0
    private var spareNv21: ByteArray? = null
    private var released = false

    @Volatile
    var isStreaming = false
        private set

    // Stream parameters: written by start() (main or camera thread), read on
    // the camera callback thread and the encode thread, so @Volatile for
    // cross-thread visibility.
    @Volatile
    private var frameIntervalMs = 1000L / DEFAULT_FPS
    @Volatile
    private var jpegQuality = DEFAULT_JPEG_QUALITY.toInt()
    @Volatile
    private var maxWidth = DEFAULT_MAX_WIDTH.toInt()
    @Volatile
    private var durationMs: Long? = null

    @Volatile
    private var lastFrameMs = 0L

    private val autoStopRunnable = Runnable {
        if (!isStreaming) return@Runnable
        isStreaming = false
        shutdown()
        onAutoStop()
    }

    /**
     * Starts (or reconfigures) streaming. Null [config] fields fall back to
     * the documented defaults. [defaultDurationMs] applies only when no
     * [config] was supplied at all — an explicit config with a null duration
     * means "stream until [stop]". No-op on a stopped (single-use) streamer.
     */
    /**
     * Thermal degradation (P3.2): multiplies the pacing interval so a hot
     * device streams fewer frames (2 = half the configured fps). 1 = no
     * degradation. Set by the owning session from the thermal ladder; read
     * on the camera thread in [shouldStream].
     */
    @Volatile
    var thermalIntervalMultiplier = 1L

    fun start(config: ApiStreamConfig?, defaultDurationMs: Long?) {
        synchronized(frameLock) { if (released) return }
        val fps = (config?.fps ?: DEFAULT_FPS).coerceAtLeast(1L)
        frameIntervalMs = 1000L / fps
        jpegQuality =
            (config?.jpegQuality ?: DEFAULT_JPEG_QUALITY).toInt().coerceIn(1, 100)
        maxWidth = (config?.maxWidth ?: DEFAULT_MAX_WIDTH).toInt().coerceAtLeast(2)
        durationMs = if (config != null) config.durationMs else defaultDurationMs
        lastFrameMs = 0L
        isStreaming = true
        scheduleAutoStop()
    }

    /**
     * Extends the auto-stop window by the configured duration (each debounced
     * re-detection). No-op for unlimited or already-stopped streams.
     */
    fun extend() {
        if (!isStreaming) return
        scheduleAutoStop()
    }

    /**
     * Stops streaming, cancels any pending auto-stop, releases the handoff
     * buffers, and shuts the encode thread down. Idempotent, and safe while
     * frames are still arriving: the listener checks [shouldStream] first,
     * and a frame already past the gate is dropped at the [released] check
     * (or, if it reached the encoder, skipped via [isStreaming]).
     */
    fun stop() {
        isStreaming = false
        timerHandler.removeCallbacks(autoStopRunnable)
        shutdown()
    }

    /**
     * Releases the handoff buffers and quits the encode thread (safely, so
     * an already-queued encode still drains — it sees [isStreaming] false
     * and just discards its buffer). Idempotent via [released].
     */
    private fun shutdown() {
        synchronized(frameLock) {
            if (released) return
            released = true
            pendingNv21 = null
            spareNv21 = null
        }
        encodeThread.quitSafely()
    }

    /**
     * Cheap per-frame gate: returns true when the next [streamYuvFrame] call
     * should encode. Paces to the configured fps using elapsed real time.
     * Call *before* copying plane data so off-cadence frames cost nothing.
     */
    fun shouldStream(): Boolean {
        if (!isStreaming) return false
        val now = SystemClock.elapsedRealtime()
        if (now - lastFrameMs < frameIntervalMs * thermalIntervalMultiplier) {
            return false
        }
        lastFrameMs = now
        return true
    }

    /**
     * Integer-subsamples in YUV space (nearest-neighbor) so the longest side
     * fits [maxWidth], converts to NV21 (handles uvPixelStride 1 and 2 plus
     * row-stride padding), and hands the result to the encode thread. Call
     * from the camera callback thread, gated by [shouldStream].
     *
     * The NV21 interleave runs HERE, on the camera thread, into the reused
     * [stagingNv21] buffer: the interleave is itself the copy that decouples
     * the streamer from the caller's reused plane arrays, so doing it here
     * adds no extra copy — and it writes at most outWidth*outHeight*1.5
     * bytes (less than re-copying the three full planes whenever the frame
     * is downscaled). The encode thread then only encodes.
     *
     * The caller may reuse [yPlane]/[uPlane]/[vPlane] as soon as this
     * returns: nothing here retains them.
     */
    fun streamYuvFrame(
        yPlane: ByteArray,
        uPlane: ByteArray,
        vPlane: ByteArray,
        width: Int,
        height: Int,
        yRowStride: Int,
        uvRowStride: Int,
        uvPixelStride: Int,
    ) {
        if (!isStreaming) return

        // Smallest integer factor with max(width, height) / factor <= maxWidth.
        val longSide = maxOf(width, height)
        val factor = ((longSide + maxWidth - 1) / maxWidth).coerceAtLeast(1)
        // Even output dimensions keep the 2x2-subsampled chroma aligned.
        val outWidth = ((width / factor) and 1.inv()).coerceAtLeast(2)
        val outHeight = ((height / factor) and 1.inv()).coerceAtLeast(2)

        // Reuse the staging buffer, growing only when a frame needs more
        // (YuvImage ignores trailing bytes, so a larger-than-needed buffer
        // from an earlier configuration is fine).
        val needed = outWidth * outHeight * 3 / 2
        var nv21 = stagingNv21
        if (nv21 == null || nv21.size < needed) nv21 = ByteArray(needed)

        var dst = 0
        for (row in 0 until outHeight) {
            val srcRow = row * factor * yRowStride
            for (col in 0 until outWidth) {
                nv21[dst++] = yPlane[srcRow + col * factor]
            }
        }
        // NV21 chroma is interleaved V,U at quarter resolution. Stepping by
        // uvPixelStride handles both planar (1) and semi-planar (2) layouts.
        for (row in 0 until outHeight / 2) {
            val srcRow = row * factor * uvRowStride
            for (col in 0 until outWidth / 2) {
                val src = srcRow + col * factor * uvPixelStride
                nv21[dst++] = vPlane[src]
                nv21[dst++] = uPlane[src]
            }
        }

        // Swap the packed frame into the 1-deep pending slot (latest wins):
        // an unconsumed pending frame is dropped and its buffer recycled as
        // the next staging buffer; otherwise take the encoder's returned
        // spare (null until the first encode completes — the next frame then
        // allocates, capping the pool at three buffers).
        val recycled: ByteArray?
        synchronized(frameLock) {
            if (released) return // stop() raced past the shouldStream gate
            recycled = if (pendingNv21 != null) {
                pendingNv21
            } else {
                val spare = spareNv21
                spareNv21 = null
                spare
            }
            pendingNv21 = nv21
            pendingWidth = outWidth
            pendingHeight = outHeight
        }
        stagingNv21 = recycled

        // One drain post per packed frame; a post landing while the encoder
        // is busy finds the slot already emptied by an earlier drain and
        // no-ops. A post after quitSafely() is silently rejected — the slot
        // was already released above in that case.
        encodeHandler.post(encodeRunnable)
    }

    /**
     * Encode-thread drain: pops the pending frame (if any), JPEG-encodes it,
     * posts the emission to the main thread, and returns the buffer to the
     * spare slot for the camera thread to stage into.
     */
    private val encodeRunnable = Runnable {
        val nv21: ByteArray?
        val outWidth: Int
        val outHeight: Int
        synchronized(frameLock) {
            nv21 = pendingNv21
            pendingNv21 = null
            outWidth = pendingWidth
            outHeight = pendingHeight
        }
        if (nv21 == null) return@Runnable // already drained (or released)

        if (isStreaming) {
            jpegStream.reset()
            YuvImage(nv21, ImageFormat.NV21, outWidth, outHeight, null)
                .compressToJpeg(Rect(0, 0, outWidth, outHeight), jpegQuality, jpegStream)

            val frame = ApiStreamFrame(
                jpegBytes = jpegStream.toByteArray(),
                width = outWidth.toLong(),
                height = outHeight.toLong(),
                rotationDegrees = rotationDegrees,
                cameraId = cameraId,
                timestampMs = System.currentTimeMillis(),
            )
            mainHandler.post {
                flutterApi.onStreamFrame(frame) { r -> if (r.isFailure) Log.w("DuetStream", "emit failed: ${r.exceptionOrNull()}") }
            }
        }

        synchronized(frameLock) {
            if (!released) spareNv21 = nv21
        }
    }

    /** Cancels and (when a duration is set) reschedules the auto-stop. */
    private fun scheduleAutoStop() {
        timerHandler.removeCallbacks(autoStopRunnable)
        durationMs?.let { timerHandler.postDelayed(autoStopRunnable, it) }
    }

    companion object {
        private const val DEFAULT_FPS = 5L
        private const val DEFAULT_JPEG_QUALITY = 70L
        private const val DEFAULT_MAX_WIDTH = 640L

        /** Auto-stop window for detection-triggered streams (default 10s). */
        const val DETECTION_STREAM_DURATION_MS = 10_000L
    }
}
