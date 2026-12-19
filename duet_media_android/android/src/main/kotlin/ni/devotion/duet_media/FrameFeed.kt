package ni.devotion.duet_media

import android.hardware.camera2.CaptureRequest
import android.os.Handler
import android.view.Surface

/**
 * The frames of one camera that leave its preview: the analyzer, the live
 * stream, and the one reader they share.
 *
 * The reader exists while one of them needs it and is as large as the live
 * stream asks for. A change of reader needs a new capture session, which
 * [Host.rebuildSession] makes. The old reader keeps draining until that session
 * runs, because closing a reader that a live session still writes to crashed
 * the camera of a Pixel 11 Pro XL.
 *
 * Confined to the thread of [ownerHandler]. Frames are read on [frameHandler],
 * which in a dual session is another thread, so [analyzer] and [streamer] are
 * volatile.
 */
internal class FrameFeed(
    private val camera: CameraProfile,
    private val flutterApi: DuetMediaFlutterApi,
    private val ownerHandler: Handler,
    private val frameHandler: Handler,
    private val thermal: ThermalState,
    /** How the screen is turned now, in degrees. */
    private val displayRotation: () -> Int,
    private val host: Host,
) {
    /** What the feed needs from the session that owns the camera. */
    interface Host {
        /** The size of the preview, which limits the size of the reader. */
        val sessionSize: PixelSize

        /** Whether another camera runs next to this one. */
        val isDual: Boolean

        /** True during a recording, which a smaller reader must not disturb. */
        val keepsReader: Boolean

        /** False when there is no camera to make a session for. */
        val hasDevice: Boolean

        fun rebuildSession()

        /** Sends the repeating request again after its targets changed. */
        fun refreshRequest()
    }

    @Volatile
    var analyzer: FrameAnalyzer? = null
        private set

    @Volatile
    private var streamer: FrameStreamer? = null

    private var reader: YuvFramePipeline? = null
    private val retiredReaders = mutableListOf<YuvFramePipeline>()
    private var target: AnalysisTarget? = null

    /** The output to add to a capture session, or null without a consumer. */
    val surface: Surface? get() = reader?.surface

    private val isIdle: Boolean get() = analyzer == null && streamer == null

    private val framesWanted: Boolean
        get() = streamer != null || analyzer?.suspended == false

    /** Starts [next], which is already configured, in place of the old one. */
    fun startAnalysis(next: FrameAnalyzer) {
        stopAnalyzer()
        next.thermalSkipMultiplier = thermal.analysisSkip
        analyzer = next
        ensureReader()
    }

    /**
     * Stops the analyzer and leaves the reader alone. Its detector closes on
     * the thread that feeds it, behind a frame that is still being read.
     */
    fun stopAnalyzer() {
        val old = analyzer ?: return
        analyzer = null
        old.stop()
        frameHandler.post { old.close() }
    }

    fun suspendAnalysis(suspended: Boolean) {
        analyzer?.suspended = suspended
        refreshTarget()
    }

    /**
     * Starts the live stream, or changes the one that runs. Without a duration
     * in [config] it stops after [defaultDurationMs], or never on null.
     */
    fun startStream(config: ApiStreamConfig?, defaultDurationMs: Long?) {
        val stream = streamer ?: newStreamer()
        stream.start(config, defaultDurationMs)
        streamer = stream
        ensureReader(mayShrink = !host.keepsReader)
    }

    /** Streams for a detection; another detection only extends the time. */
    fun streamForDetection(config: ApiStreamConfig?) {
        val running = streamer?.takeIf { it.isStreaming }
        if (running != null) {
            running.extend()
            return
        }
        startStream(config, FrameStreamer.DETECTION_STREAM_DURATION_MS)
    }

    fun stopStream() {
        val old = streamer ?: return
        streamer = null
        old.stop()
        releaseReader()
    }

    fun refreshThermal() {
        analyzer?.thermalSkipMultiplier = thermal.analysisSkip
        streamer?.thermalIntervalMultiplier = thermal.streamInterval
    }

    /**
     * Makes sure the reader has the size its consumers need.
     *
     * @param mayShrink false keeps a larger reader, so a change during a
     *   recording does not interrupt it
     * @param rebuild false leaves the new capture session to the caller
     */
    fun ensureReader(mayShrink: Boolean = true, rebuild: Boolean = true) {
        refreshTarget()
        val wanted = YuvFramePipeline.sourceSizeFor(
            camera.characteristics(), streamer?.liveRequest, host.sessionSize, host.isDual,
        )
        val current = reader
        if (current != null && current.size == wanted) return
        if (current != null && !mayShrink && current.size.area >= wanted.area) return
        current?.let(::retire)
        reader = YuvFramePipeline(wanted, frameHandler, { analyzer }, { streamer })
        if (rebuild) rebuildSession()
    }

    /** Gives a reader that nobody needs back, or the part nobody needs. */
    fun releaseReader() {
        val current = reader ?: return
        if (!isIdle) {
            ensureReader(mayShrink = !host.keepsReader)
            return
        }
        reader = null
        retire(current)
        rebuildSession()
    }

    /** Lets the reader shrink to what is needed, for a session made next. */
    fun shrinkReader() {
        if (reader != null) ensureReader(rebuild = false)
    }

    /**
     * Adds [output], the surface the running session was made with, to its
     * repeating request while somebody reads the frames.
     *
     * @param required true when the request has no other target
     */
    fun attach(request: CaptureRequest.Builder, output: Surface?, required: Boolean = false) {
        target = AnalysisTarget(request, output, required).also { it.update(framesWanted) }
    }

    /** Closes the readers no session writes to any more. */
    fun closeRetired() {
        retiredReaders.forEach { it.close() }
        retiredReaders.clear()
    }

    /** Stops everything at once; the camera is gone or about to be. */
    fun close() {
        stopAnalyzer()
        streamer?.stop()
        streamer = null
        reader?.close()
        reader = null
        closeRetired()
    }

    private fun newStreamer(): FrameStreamer {
        val stream = FrameStreamer(
            flutterApi = flutterApi,
            cameraId = camera.cameraId,
            uprightRotation = { camera.captureOrientation(displayRotation()) },
            timerHandler = ownerHandler,
            onAutoStop = {
                streamer = null
                releaseReader()
            },
        )
        stream.thermalIntervalMultiplier = thermal.streamInterval
        return stream
    }

    /** Stops the camera making frames nobody reads, and starts it again. */
    private fun refreshTarget() {
        if (target?.update(framesWanted) == true) host.refreshRequest()
    }

    private fun retire(old: YuvFramePipeline) {
        old.retire()
        retiredReaders.add(old)
    }

    private fun rebuildSession() {
        if (!host.hasDevice) {
            closeRetired()
            return
        }
        host.rebuildSession()
    }
}
