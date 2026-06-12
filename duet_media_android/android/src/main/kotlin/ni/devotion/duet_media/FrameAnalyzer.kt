package ni.devotion.duet_media

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import ni.devotion.guard_nest_native.NativeDetector

/**
 * Delegates frame analysis to the guard_nest_native C++ library via JNI.
 *
 * Runs motion detection on every analyzed frame and, when a TFLite model is
 * configured, object detection too. When an object is detected above the
 * threshold it emits the result to Dart and (when the config enables any
 * detection action) fires [onDetectionEvent], debounced so it fires once per
 * event rather than every frame. The analyzer is action-agnostic: the owning
 * session holds the [ApiDetectionActionConfig] and decides what each event
 * triggers. [onDetectionEvent] runs synchronously on the camera callback
 * thread that called [analyzeYuvFrame].
 *
 * Each analyzer owns its own [NativeDetector] (one per camera stream) and
 * stamps every result with its source camera identity, so Dart can tell
 * streams apart when both cameras analyze concurrently.
 *
 * [onModelLoadError] fires synchronously on the thread that called
 * [configure] when a configured model path fails to load, carrying the
 * native detector's error message so the owning session can surface it.
 */
class FrameAnalyzer(
    private val flutterApi: DuetMediaFlutterApi,
    private val cameraId: String,
    private val lensDirection: ApiLensDirection,
    private val onDetectionEvent: () -> Unit = {},
    private val onModelLoadError: (String) -> Unit = {},
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val detector = NativeDetector()

    private var frameCounter = 0
    private var skipFrames = 3
    private var motionThreshold = 0.05f
    private var deadZone = 15
    private var enableHumanDetection = false
    // Average-luminance floor below which a frame is reported as low-light.
    private var lowLightThreshold = DEFAULT_LOW_LIGHT_THRESHOLD

    // Object detection (TFLite)
    private var modelLoaded = false
    private var detectionThreshold = 0.5f
    // Whether the config enabled at least one detection action — gates the
    // debounced event so sessions are only poked when there is work to do.
    private var actionsEnabled = false
    private var debounceMs = DEFAULT_DEBOUNCE_MS
    private var lastActionMs = 0L

    // Class allowlist (empty = accept all) and consecutive-hit filter state.
    // The same class must win [consecutiveHits] analyzed frames in a row
    // before it is reported, suppressing single-frame misclassifications.
    private var allowedClassIds: Set<Long> = emptySet()
    private var consecutiveHits = 1
    private var lastWinnerClassId: Long? = null
    private var winnerRunLength = 0

    @Volatile
    private var isAnalyzing = false

    fun configure(config: ApiFrameAnalysisConfig) {
        // Analyze 1 of every N frames (N >= 1). N = 1 analyzes every frame.
        skipFrames = (config.skipFrames ?: 3).toInt().coerceAtLeast(1)
        motionThreshold = (config.motionThreshold ?: 0.05).toFloat()
        deadZone = (config.motionDeadZone ?: 15).toInt()
        enableHumanDetection = config.enableHumanDetection ?: false
        lowLightThreshold =
            (config.lowLightThreshold ?: DEFAULT_LOW_LIGHT_THRESHOLD).coerceIn(0.0, 1.0)
        detectionThreshold = (config.detectionThreshold ?: 0.5).toFloat()
        actionsEnabled = config.actions?.let {
            it.takePhoto == true || it.startRecording == true || it.startStreaming == true
        } ?: false
        debounceMs = config.debounceMs ?: DEFAULT_DEBOUNCE_MS
        allowedClassIds = config.allowedClassIds?.toHashSet() ?: emptySet()
        consecutiveHits = (config.consecutiveHits ?: 1L).toInt().coerceAtLeast(1)
        frameCounter = 0
        lastActionMs = 0L
        lastWinnerClassId = null
        winnerRunLength = 0

        detector.reset()

        val modelPath = config.modelPath
        modelLoaded = if (modelPath != null) {
            val loaded = detector.loadModel(modelPath)
            if (!loaded) {
                // lastError() is per-context and must be read on the thread
                // that made the failing call — loadModel ran right here.
                val error = detector.lastError()
                onModelLoadError(error.ifEmpty { "Failed to load model: $modelPath" })
            }
            loaded
        } else {
            false
        }

        isAnalyzing = true
    }

    /**
     * Stops analysis immediately: in-flight and future [analyzeYuvFrame]
     * calls become no-ops. Does NOT release the native detector — the owner
     * must post [close] onto the handler that runs this analyzer's frames so
     * the native teardown can never race an in-flight inference.
     */
    fun stop() {
        isAnalyzing = false
    }

    /**
     * Releases the native detector. Must run on the handler thread that
     * calls [analyzeYuvFrame] (after [stop]), so the close is strictly
     * ordered after any in-flight inference on the native context.
     */
    fun close() {
        detector.close()
    }

    /**
     * Cheap per-frame gate: returns true when the next [analyzeYuvFrame] call
     * will actually run analysis. Call this *before* copying plane data out of
     * the [android.media.Image], so skipped frames cost nothing.
     */
    fun shouldAnalyze(): Boolean {
        if (!isAnalyzing) return false
        val process = frameCounter % skipFrames == 0
        frameCounter = (frameCounter + 1) % skipFrames
        return process
    }

    /**
     * Analyzes a YUV_420_888 frame for motion, optional human presence, and
     * optional TFLite object detection (full-color: the U/V planes feed a
     * YUV→RGB conversion in native code, which scores far better than
     * grayscale). Call from the camera callback thread, gated by
     * [shouldAnalyze].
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
        // [classId, score, y0,x0,y1,x1] per detection.
        var objectDetected = false
        var objectClassId: Long? = null
        var objectScore = 0.0
        if (modelLoaded) {
            val dets = detector.detectObjectsYuv(
                yPlane, uPlane, vPlane, width, height,
                yRowStride, uvRowStride, uvPixelStride, detectionThreshold,
            )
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
                    maybeTriggerEvent()
                }
            } else {
                lastWinnerClassId = null
                winnerRunLength = 0
            }
        }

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
        )
        mainHandler.post {
            flutterApi.onAnalysisResult(result) {}
        }
    }

    /** Fires the detection event at most once per [debounceMs]. */
    private fun maybeTriggerEvent() {
        if (!actionsEnabled) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastActionMs < debounceMs) return
        lastActionMs = now
        onDetectionEvent()
    }

    companion object {
        private const val DEFAULT_DEBOUNCE_MS = 3000L
        private const val DEFAULT_LOW_LIGHT_THRESHOLD = 0.15

        // Luminance sampling step (pixels) along both axes.
        private const val LUMA_SUBSAMPLE = 16
    }
}
