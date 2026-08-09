package ni.devotion.duet_media

import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import java.util.concurrent.atomic.AtomicLong

/**
 * Rolling analysis-path measurements for one camera stream. All values are
 * exponential moving averages except the counters. Snapshot type — safe to
 * hand across threads.
 */
data class AnalyzerPerfStats(
    val analyzedFrames: Long,
    val droppedFrames: Long,
    val analyzedFps: Double,
    /** Camera-thread staging copy, microseconds (EMA). */
    val stagingCopyUs: Double,
    /** Worker-thread native analysis (motion+human+model), microseconds (EMA). */
    val nativeAnalysisUs: Double,
    /** Delegate the detector runs on: nnapi / xnnpack / cpu / none. */
    val activeDelegate: String,
    /**
     * The analysis skip currently in effect: the configured skipFrames when
     * fixed, or the auto-tuned value when analysisLoadTarget is set (P2.4).
     */
    val effectiveSkipFrames: Long,
)

/**
 * Delegates frame analysis to the plugin's embedded C++ detection library
 * (duet_media_native) via JNI.
 *
 * Runs motion detection on every analyzed frame and, when a TFLite model is
 * configured, object detection too. When an object is detected above the
 * threshold it emits the result (with bounding boxes) to Dart and (when the
 * winning class's action set enables any detection action) fires
 * [onDetectionEvent] with the winning class id, debounced so it fires once
 * per event rather than every frame. The analyzer is action-agnostic beyond
 * that gate: the owning session holds the [ApiDetectionActionConfig]s
 * (default + per-class overrides, F2.4) and decides what each event
 * triggers.
 *
 * Threading: analysis runs on the analyzer's OWN worker thread, never the
 * camera callback thread — model inference takes tens of milliseconds, and
 * on the camera handler it would delay session callbacks, photo resolution,
 * and auto-stop timers (visible preview jank). [analyzeYuvFrame] (camera
 * thread) copies the planes into analyzer-owned staging buffers and posts
 * the work; when the worker is still busy with the previous frame the new
 * frame is dropped (latest-wins), so a slow model self-paces instead of
 * queueing. Consequently [onDetectionEvent] and [onModelLoadError] fire on
 * the worker thread — both owners only call posting-safe APIs.
 *
 * Each analyzer owns its own [NativeDetector] (one per camera stream) and
 * stamps every result with its source camera identity, so Dart can tell
 * streams apart when both cameras analyze concurrently.
 */
class FrameAnalyzer(
    private val flutterApi: DuetMediaFlutterApi,
    private val cameraId: String,
    private val lensDirection: ApiLensDirection,
    private val onDetectionEvent: (Long) -> Unit = {},
    private val onModelLoadError: (String) -> Unit = {},
    /**
     * Worker to run native detector calls on. When null this analyzer
     * creates and owns its own thread (single-camera behavior).
     *
     * Dual mode passes ONE worker to both analyzers (roadmap P5.3) so
     * their inferences serialize instead of running concurrently. Two
     * concurrent XNNPACK pools of 4 threads each oversubscribe an
     * 8-core phone: measured on a Pixel 7 Pro, per-inference latency
     * went 41 ms single-camera to ~202 ms in dual (4.9x) while CPU only
     * doubled — i.e. the extra power bought descheduled threads, not
     * work. Sharing the worker keeps exactly one pool hot at a time.
     *
     * Safe because analyzers share no state: each owns its own
     * [NativeDetector], and posting to one looper preserves each
     * analyzer's own call ordering.
     */
    sharedWorker: Handler? = null,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val detector = NativeDetector()

    // Worker that owns ALL native detector calls (load, reset, inference,
    // close), so they are mutually ordered without locks.
    private val analysisThread: HandlerThread? =
        if (sharedWorker == null) {
            HandlerThread("FrameAnalysis-$cameraId").apply { start() }
        } else {
            null
        }
    private val analysisHandler: Handler =
        sharedWorker ?: Handler(analysisThread!!.looper)

    private var frameCounter = 0
    private var skipFrames = 3

    // Inference thread cap from the last configure(); replayed on model
    // hot-swap so a swap never silently reverts to the auto policy.
    private var analysisThreads = 0

    // Motion-gated inference (roadmap P5.1). When enabled the model runs
    // only on frames that saw motion, plus a forced run every
    // [modelKeepAliveMs] so a subject that arrived without tripping the
    // motion threshold is still found. While inference is skipped the
    // last detection set is replayed — the scene did not move, so it is
    // still the best estimate, and overlays/trackers stay steady rather
    // than flickering objects out and back in.
    /**
     * Suspended analysis (roadmap P5.5): frames are dropped at the
     * cheapest gate while the model and analyzer state stay loaded, so
     * resuming costs nothing. Written from the platform thread, read per
     * frame — @Volatile rather than confined, since it crosses threads.
     */
    @Volatile
    var suspended = false

    // Duty-cycled analysis (roadmap P5.4): analyse for dutyOnMs, rest for
    // dutyOffMs. dutyOffMs <= 0 analyses continuously.
    private var dutyOnMs = 0L
    private var dutyOffMs = 0L
    private var dutyStartMs = 0L

    private var modelOnMotionOnly = false
    private var modelKeepAliveMs = DEFAULT_MODEL_KEEP_ALIVE_MS
    private var lastInferenceMs = 0L
    private var cachedBoxes: List<ApiDetectionBox>? = null
    private var cachedObjectDetected = false
    private var cachedObjectClassId: Long? = null
    private var cachedObjectScore = 0.0

    // Adaptive cadence (P2.4). When [loadTarget] is set the effective skip
    // is re-solved on every delivered frame so the worker's busy fraction
    // (nativeAnalysisUs / (skip * frameIntervalUs)) tracks the target;
    // [skipFrames] becomes the floor. Camera thread computes, any thread
    // reads via [perfStats].
    private var loadTarget = 0.0  // 0 = fixed cadence
    private var frameIntervalUsEma = 0.0  // camera-thread only
    private var lastArrivalNs = 0L  // camera-thread only
    @Volatile
    private var effectiveSkip = 3

    /**
     * Thermal degradation (P3.2): multiplies the effective analysis skip
     * (fixed or adaptive) so a hot device analyzes fewer frames. 1 = no
     * degradation. Set by the owning session from the thermal ladder;
     * read on the camera thread in [shouldAnalyze].
     */
    @Volatile
    var thermalSkipMultiplier = 1
    private var motionThreshold = 0.05f
    private var deadZone = 15
    private var enableHumanDetection = false
    // Average-luminance floor below which a frame is reported as low-light.
    private var lowLightThreshold = DEFAULT_LOW_LIGHT_THRESHOLD

    // Object detection (TFLite)
    @Volatile
    private var modelLoaded = false
    // Delegate preference from the last configure(), reused by [setModel]
    // so a hot-swapped model lands on the same rung the config asked for.
    private var delegatePref = 0
    private var detectionThreshold = 0.5f
    // Max detections reported per analyzed frame (P2.3 knob; 1..64).
    private var maxDetections = DEFAULT_MAX_DETECTIONS
    // Whether the config's DEFAULT action set enables at least one action,
    // plus the per-class enablement overrides (F2.4) — together they gate
    // the debounced event so sessions are only poked when the winning
    // class has work to do.
    private var actionsEnabled = false
    private var classActionsEnabled: Map<Long, Boolean> = emptyMap()
    private var debounceMs = DEFAULT_DEBOUNCE_MS
    private var lastActionMs = 0L

    // Class allowlist (empty = accept all) and consecutive-hit filter state.
    // The same class must win [consecutiveHits] analyzed frames in a row
    // before it is reported, suppressing single-frame misclassifications.
    // Written on the worker thread (runAnalysis) after configure().
    private var allowedClassIds: Set<Long> = emptySet()
    private var consecutiveHits = 1
    private var lastWinnerClassId: Long? = null
    private var winnerRunLength = 0

    @Volatile
    private var isAnalyzing = false

    // Latest-wins handoff: staging buffers are written by the camera thread
    // only while [workerBusy] is false and read by the worker only after
    // the post() that set it true, so the two threads never touch them
    // concurrently. Grown on demand, reused across frames.
    @Volatile
    private var workerBusy = false
    private var stagedY = ByteArray(0)
    private var stagedU = ByteArray(0)
    private var stagedV = ByteArray(0)

    // Perf counters (P0 roadmap): cheap enough to run always — two atomics
    // and a few volatile EMAs per analyzed frame. Written from the camera
    // thread (copy timing, drops) and the worker (native timing, fps);
    // read from any thread via [perfStats].
    private val analyzedFrames = AtomicLong()
    private val droppedFrames = AtomicLong()
    @Volatile private var stagingCopyUsEma = 0.0
    @Volatile private var nativeAnalysisUsEma = 0.0
    @Volatile private var analyzedFpsEma = 0.0
    @Volatile private var activeDelegate = "none"
    private var lastAnalysisUptimeNs = 0L  // worker-thread only

    /** EMA update with a 0.2 blend — stable after ~10 samples. */
    private fun ema(current: Double, sample: Double): Double =
        if (current == 0.0) sample else current * 0.8 + sample * 0.2

    /** Snapshot of this analyzer's rolling measurements. Any thread. */
    fun perfStats(): AnalyzerPerfStats = AnalyzerPerfStats(
        analyzedFrames = analyzedFrames.get(),
        droppedFrames = droppedFrames.get(),
        analyzedFps = analyzedFpsEma,
        stagingCopyUs = stagingCopyUsEma,
        nativeAnalysisUs = nativeAnalysisUsEma,
        activeDelegate = activeDelegate,
        effectiveSkipFrames = effectiveSkip.toLong(),
    )

    fun configure(config: ApiFrameAnalysisConfig) {
        // Analyze 1 of every N frames (N >= 1). N = 1 analyzes every frame.
        skipFrames = (config.skipFrames ?: 3).toInt().coerceAtLeast(1)
        // Adaptive cadence (P2.4): outside the valid band means fixed.
        loadTarget = (config.analysisLoadTarget ?: 0.0)
            .takeIf { it in MIN_LOAD_TARGET..MAX_LOAD_TARGET } ?: 0.0
        effectiveSkip = skipFrames
        frameIntervalUsEma = 0.0
        lastArrivalNs = 0L
        motionThreshold = (config.motionThreshold ?: 0.05).toFloat()
        deadZone = (config.motionDeadZone ?: 15).toInt()
        enableHumanDetection = config.enableHumanDetection ?: false
        lowLightThreshold =
            (config.lowLightThreshold ?: DEFAULT_LOW_LIGHT_THRESHOLD).coerceIn(0.0, 1.0)
        detectionThreshold = (config.detectionThreshold ?: 0.5).toFloat()
        maxDetections = (config.maxDetections ?: DEFAULT_MAX_DETECTIONS)
            .toInt().coerceIn(1, MAX_MAX_DETECTIONS)
        actionsEnabled = config.actions?.enablesAnything() ?: false
        classActionsEnabled = config.classActions
            ?.associate { it.classId to it.actions.enablesAnything() }
            ?: emptyMap()
        debounceMs = config.debounceMs ?: DEFAULT_DEBOUNCE_MS
        val newAllowed = config.allowedClassIds?.toHashSet() ?: emptySet<Long>()
        val newHits = (config.consecutiveHits ?: 1L).toInt().coerceAtLeast(1)
        frameCounter = 0
        lastActionMs = 0L

        val modelPath = config.modelPath
        // Delegate ladder preference (P2.2): auto is XNNPACK -> CPU; a
        // named rung pins it (with CPU as the only fallback).
        delegatePref = when (config.preferredDelegate) {
            "nnapi" -> 1
            "xnnpack" -> 2
            "cpu" -> 3
            else -> 0
        }
        val pref = delegatePref
        // Inference thread cap (roadmap P3.6): 0 = the native auto policy.
        // Fewer threads is the strongest lever against sustained heat.
        val threads = (config.analysisThreads ?: 0L).toInt()
        analysisThreads = threads
        dutyOnMs = (config.analysisDutyOnMs ?: 0L).coerceAtLeast(0L)
        dutyOffMs = (config.analysisDutyOffMs ?: 0L).coerceAtLeast(0L)
        // A configure starts the cycle analysing, so the first burst is
        // immediate rather than landing mid-rest.
        dutyStartMs = SystemClock.elapsedRealtime()
        modelOnMotionOnly = config.modelOnMotionOnly ?: false
        modelKeepAliveMs =
            config.modelKeepAliveMs ?: DEFAULT_MODEL_KEEP_ALIVE_MS
        // A new configuration invalidates the replay cache: its boxes
        // describe the old model/threshold/allowlist.
        lastInferenceMs = 0L
        cachedBoxes = null
        cachedObjectDetected = false
        cachedObjectClassId = null
        cachedObjectScore = 0.0
        // All native work (reset, model load) happens on the worker thread:
        // a model load takes hundreds of milliseconds (disk + interpreter
        // build) and would freeze preview callbacks if run on the camera
        // thread that calls configure(). Filter state lives with it.
        analysisHandler.post {
            allowedClassIds = newAllowed
            consecutiveHits = newHits
            lastWinnerClassId = null
            winnerRunLength = 0
            detector.reset()
            modelLoaded = if (modelPath != null) {
                val loaded = detector.loadModel(modelPath, pref, threads)
                activeDelegate = detector.delegateName()
                if (!loaded) {
                    // lastError() is per-context and must be read on the
                    // thread that made the failing call.
                    val error = detector.lastError()
                    onModelLoadError(
                        error.ifEmpty { "Failed to load model: $modelPath" },
                    )
                }
                loaded
            } else {
                false
            }
        }

        isAnalyzing = true
    }

    /**
     * Hot-swaps the detection model (F2.5) without restarting analysis:
     * the load is posted onto the worker (strictly ordered after any
     * in-flight inference), motion analysis and the current model keep
     * running until it lands, and a failed load keeps the previous model
     * (the native swap is atomic). The consecutive-hit run resets — class
     * ids change meaning with the model. [onDone] fires on the worker
     * thread with success and, on failure, the native error message.
     */
    fun setModel(modelPath: String, onDone: (Boolean, String) -> Unit) {
        val pref = delegatePref
        val threads = analysisThreads
        analysisHandler.post {
            lastWinnerClassId = null
            winnerRunLength = 0
            val loaded = detector.loadModel(modelPath, pref, threads)
            activeDelegate = detector.delegateName()
            if (loaded) {
                modelLoaded = true
                onDone(true, "")
            } else {
                // The previous model (if any) is still loaded and running;
                // modelLoaded keeps its value.
                val error = detector.lastError()
                onDone(
                    false,
                    error.ifEmpty { "Failed to load model: $modelPath" },
                )
            }
        }
    }

    /**
     * Stops analysis immediately: in-flight and future [analyzeYuvFrame]
     * calls become no-ops. Does NOT release the native detector — call
     * [close] for that.
     */
    fun stop() {
        isAnalyzing = false
    }

    /**
     * Releases the native detector and shuts the worker thread down. Safe
     * to call from any thread: the close is posted onto the worker, so it
     * is strictly ordered after any in-flight inference.
     */
    fun close() {
        analysisHandler.post { detector.close() }
        // Only quit a thread this analyzer created: a shared worker is
        // owned by the session and may still serve the other camera.
        analysisThread?.quitSafely()
    }

    /**
     * Cheap per-frame gate: returns true when the next [analyzeYuvFrame] call
     * will actually run analysis. Call this *before* copying plane data out of
     * the [android.media.Image], so skipped frames cost nothing.
     */
    fun shouldAnalyze(): Boolean {
        if (!isAnalyzing || suspended) return false
        // Duty cycle (P5.4): checked before the arrival-cadence bookkeeping
        // below and before any staging copy, so an idle span costs a
        // modulo. The camera keeps streaming; only analysis rests.
        if (dutyOffMs > 0) {
            val period = dutyOnMs + dutyOffMs
            val phase = (SystemClock.elapsedRealtime() - dutyStartMs) % period
            if (phase >= dutyOnMs) return false
        }
        // Arrival cadence is measured on every DELIVERED frame (before skip
        // gating) — it is the camera's rate, not the analysis rate.
        val nowNs = System.nanoTime()
        if (lastArrivalNs != 0L) {
            val gapUs = (nowNs - lastArrivalNs) / 1_000.0
            // Guard against stalls (app pause) polluting the cadence EMA.
            if (gapUs < MAX_PLAUSIBLE_GAP_US) {
                frameIntervalUsEma = ema(frameIntervalUsEma, gapUs)
            }
        }
        lastArrivalNs = nowNs

        // Adaptive skip (P2.4): busy fraction = analysisUs/(skip*intervalUs);
        // solve for the skip that puts it at the target. Configured
        // skipFrames is the floor, MAX_ADAPTIVE_SKIP the ceiling.
        val baseSkip = if (loadTarget > 0.0 &&
            frameIntervalUsEma > 0.0 && nativeAnalysisUsEma > 0.0
        ) {
            Math.ceil(nativeAnalysisUsEma / (loadTarget * frameIntervalUsEma))
                .toInt().coerceIn(skipFrames, MAX_ADAPTIVE_SKIP)
        } else {
            skipFrames
        }
        // Thermal degradation multiplies whatever cadence is in effect
        // (P3.2), capped so even a hot device keeps analyzing occasionally.
        val skip = (baseSkip * thermalSkipMultiplier)
            .coerceAtMost(MAX_THERMAL_SKIP)
        effectiveSkip = skip

        if (frameCounter >= skip) frameCounter = 0
        val process = frameCounter == 0
        frameCounter++
        return process
    }

    /**
     * Hands a YUV_420_888 frame off to the analysis worker (motion, optional
     * human presence, optional TFLite object detection — full-color: the U/V
     * planes feed a YUV→RGB conversion in native code, which scores far
     * better than grayscale). Call from the camera callback thread, gated by
     * [shouldAnalyze]. Returns immediately; when the worker is still busy
     * with the previous frame, this frame is dropped (latest-wins).
     *
     * The input arrays are copied before this returns, so callers may reuse
     * them for the next frame.
     */
    fun analyzeYuvFrame(
        yPlane: ByteArray,
        uPlane: ByteArray,
        vPlane: ByteArray,
        width: Int,
        height: Int,
        yRowStride: Int,
        uvRowStride: Int,
        uvPixelStride: Int,
    ) {
        if (!isAnalyzing) return
        if (workerBusy) {
            droppedFrames.incrementAndGet()
            return
        }

        val copyStartNs = System.nanoTime()
        val ySize = yRowStride * height
        val chromaRows = (height + 1) / 2
        val uvSize = uvRowStride * chromaRows
        if (stagedY.size < ySize) stagedY = ByteArray(ySize)
        if (stagedU.size < uvSize) stagedU = ByteArray(uvSize)
        if (stagedV.size < uvSize) stagedV = ByteArray(uvSize)
        // The source arrays may be larger than the geometry needs (reused,
        // grow-only buffers); copy only what the strides say is real.
        System.arraycopy(yPlane, 0, stagedY, 0, minOf(ySize, yPlane.size))
        System.arraycopy(uPlane, 0, stagedU, 0, minOf(uvSize, uPlane.size))
        System.arraycopy(vPlane, 0, stagedV, 0, minOf(uvSize, vPlane.size))
        stagingCopyUsEma =
            ema(stagingCopyUsEma, (System.nanoTime() - copyStartNs) / 1_000.0)

        workerBusy = true
        analysisHandler.post {
            try {
                runAnalysis(width, height, yRowStride, uvRowStride, uvPixelStride)
            } finally {
                workerBusy = false
            }
        }
    }

    /** Full analysis of the staged frame. Worker thread only. */
    private fun runAnalysis(
        width: Int,
        height: Int,
        yRowStride: Int,
        uvRowStride: Int,
        uvPixelStride: Int,
    ) {
        if (!isAnalyzing) return
        val yPlane = stagedY
        val uPlane = stagedU
        val vPlane = stagedV

        // Perf: frame cadence + native-section timing (P0 roadmap).
        val startNs = System.nanoTime()
        if (lastAnalysisUptimeNs != 0L) {
            val gapS = (startNs - lastAnalysisUptimeNs) / 1e9
            if (gapS > 0) analyzedFpsEma = ema(analyzedFpsEma, 1.0 / gapS)
        }
        lastAnalysisUptimeNs = startNs
        analyzedFrames.incrementAndGet()

        // Average frame luminance from the Y plane, normalized to 0.0–1.0.
        // Subsampled every LUMA_SUBSAMPLE-th pixel in both axes (honoring
        // yRowStride), so the cost is ~1/256th of a full scan — negligible.
        var lumaSum = 0L
        var lumaCount = 0
        var row = 0
        while (row < height) {
            val rowOffset = row * yRowStride
            var col = 0
            while (col < width) {
                lumaSum += yPlane[rowOffset + col].toInt() and 0xFF
                lumaCount++
                col += LUMA_SUBSAMPLE
            }
            row += LUMA_SUBSAMPLE
        }
        val luminance = if (lumaCount > 0) lumaSum / (255.0 * lumaCount) else 0.0

        // Motion detection (luminance only).
        val motionResult = detector.detectMotion(
            yPlane, width, height, yRowStride, motionThreshold, deadZone,
        )
        val changePercentage = motionResult[0]
        val motionDetected = motionResult[1] > 0.5f

        // Human detection (heuristic; reuses this detector's motion diff).
        var humanDetected = false
        var humanConfidence = 0.0
        if (enableHumanDetection && motionDetected) {
            val humanResult = detector.detectHuman(yPlane, width, height, yRowStride)
            humanDetected = humanResult[0] > 0.5f
            humanConfidence = humanResult[2].toDouble()
        }

        // Object detection (TFLite, RGB). Returns flat
        // [classId, score, y0,x0,y1,x1] per detection, sorted by score.
        var objectDetected = false
        var objectClassId: Long? = null
        var objectScore = 0.0
        var detectionBoxes: List<ApiDetectionBox>? = null
        // Motion gate (P5.1): inference is 50-150x the cost of motion
        // detection, so a still scene must not pay for it. The keep-alive
        // still forces a run periodically, and the first frame after
        // configure always runs (lastInferenceMs == 0).
        val nowMs = SystemClock.elapsedRealtime()
        val runModel = modelLoaded && (
            !modelOnMotionOnly ||
                motionDetected ||
                nowMs - lastInferenceMs >= modelKeepAliveMs
            )
        if (modelLoaded && !runModel) {
            // Static scene: replay the last known detections unchanged.
            // Deliberately does NOT re-run the consecutive-hit filter or
            // fire detection actions — there is no new evidence, and a
            // frozen scene must not re-trigger a photo or recording.
            detectionBoxes = cachedBoxes
            objectDetected = cachedObjectDetected
            objectClassId = cachedObjectClassId
            objectScore = cachedObjectScore
        }
        if (runModel) {
            lastInferenceMs = nowMs
            val dets = detector.detectObjectsYuv(
                yPlane, uPlane, vPlane, width, height,
                yRowStride, uvRowStride, uvPixelStride, detectionThreshold,
                maxDetections,
            )
            // Every above-threshold detection crosses to Dart as a bounding
            // box (overlays want all of them, not just the top winner).
            if (dets.size >= 6) {
                val boxes = ArrayList<ApiDetectionBox>(dets.size / 6)
                var b = 0
                while (b + 5 < dets.size) {
                    boxes.add(
                        ApiDetectionBox(
                            classId = dets[b].toLong(),
                            score = dets[b + 1].toDouble(),
                            ymin = dets[b + 2].toDouble(),
                            xmin = dets[b + 3].toDouble(),
                            ymax = dets[b + 4].toDouble(),
                            xmax = dets[b + 5].toDouble(),
                        ),
                    )
                    b += 6
                }
                detectionBoxes = boxes
            }
            // Model sorts by score descending, so the first detection whose
            // class passes the allowlist is the top allowed result. Native
            // reports the raw model class id; Dart owns the id-to-label
            // mapping.
            var winnerClassId: Long? = null
            var winnerScore = 0.0
            var i = 0
            while (i + 5 < dets.size) {
                val classId = dets[i].toLong()
                if (allowedClassIds.isEmpty() || classId in allowedClassIds) {
                    winnerClassId = classId
                    winnerScore = dets[i + 1].toDouble()
                    break
                }
                i += 6
            }
            // Consecutive-hit filter: report (and act) only once the same
            // class has won N analyzed frames in a row. A frame with no
            // allowed detection resets the run.
            if (winnerClassId != null) {
                winnerRunLength =
                    if (winnerClassId == lastWinnerClassId) winnerRunLength + 1 else 1
                lastWinnerClassId = winnerClassId
                if (winnerRunLength >= consecutiveHits) {
                    objectDetected = true
                    objectClassId = winnerClassId
                    objectScore = winnerScore
                    maybeTriggerEvent(winnerClassId)
                }
            } else {
                lastWinnerClassId = null
                winnerRunLength = 0
            }
            cachedBoxes = detectionBoxes
            cachedObjectDetected = objectDetected
            cachedObjectClassId = objectClassId
            cachedObjectScore = objectScore
        }

        nativeAnalysisUsEma =
            ema(nativeAnalysisUsEma, (System.nanoTime() - startNs) / 1_000.0)

        val result = ApiAnalysisResult(
            motionDetected = motionDetected,
            changePercentage = changePercentage.toDouble(),
            humanDetected = humanDetected,
            humanConfidence = humanConfidence,
            objectDetected = objectDetected,
            objectScore = objectScore,
            objectClassId = objectClassId,
            lensDirection = lensDirection,
            cameraId = cameraId,
            luminance = luminance,
            lowLight = luminance < lowLightThreshold,
            detections = detectionBoxes,
        )
        mainHandler.post {
            flutterApi.onAnalysisResult(result) {}
        }
    }

    /**
     * Fires the detection event for [classId] at most once per [debounceMs].
     * A class with a per-class override uses that override's enablement;
     * others use the default action set's. The debounce window is global
     * across classes — an event for one class holds the window for all.
     */
    private fun maybeTriggerEvent(classId: Long) {
        if (!(classActionsEnabled[classId] ?: actionsEnabled)) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastActionMs < debounceMs) return
        lastActionMs = now
        onDetectionEvent(classId)
    }

    companion object {
        /** True when this action set triggers at least one action. */
        private fun ApiDetectionActionConfig.enablesAnything(): Boolean =
            takePhoto == true || startRecording == true ||
                startStreaming == true

        private const val DEFAULT_MAX_DETECTIONS = 16
        private const val MAX_MAX_DETECTIONS = 64

        private const val DEFAULT_DEBOUNCE_MS = 3000L

        // Forced-inference interval for motion-gated analysis (P5.1):
        // bounds how long a subject that never tripped the motion
        // threshold can go unseen, and how stale a replayed detection
        // set can get.
        private const val DEFAULT_MODEL_KEEP_ALIVE_MS = 5000L
        private const val DEFAULT_LOW_LIGHT_THRESHOLD = 0.15

        // Luminance sampling step (pixels) along both axes.
        private const val LUMA_SUBSAMPLE = 16

        // Adaptive cadence (P2.4): accepted analysisLoadTarget band and the
        // hard ceiling on the auto-tuned skip (~1 analysis/s at 30 fps).
        private const val MIN_LOAD_TARGET = 0.05
        private const val MAX_LOAD_TARGET = 0.9
        private const val MAX_ADAPTIVE_SKIP = 30

        // Ceiling on the thermally-multiplied skip (~1 analysis every 2 s
        // at 30 fps) — degradation never fully stops analysis.
        private const val MAX_THERMAL_SKIP = 60

        // Frame-arrival gaps above this (0.5 s) are treated as stalls and
        // excluded from the cadence EMA.
        private const val MAX_PLAUSIBLE_GAP_US = 500_000.0
    }
}
