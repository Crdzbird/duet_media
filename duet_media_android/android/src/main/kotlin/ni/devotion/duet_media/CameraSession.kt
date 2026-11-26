package ni.devotion.duet_media

/**
 * Maps the host-API codec name to a MediaRecorder encoder (F3.3):
 * 'hevc' -> HEVC on API 24+ (falling back to H.264 below — MediaRecorder
 * has no HEVC constant there); anything else -> H.264.
 */
internal fun videoEncoderFor(videoCodec: String?): Int =
    if (videoCodec == "hevc" &&
        android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N
    ) {
        android.media.MediaRecorder.VideoEncoder.HEVC
    } else {
        android.media.MediaRecorder.VideoEncoder.H264
    }

/**
 * Thermal degradation ladder (roadmap P3.2), shared by both sessions.
 * Policy: shave analysis cadence first (cheapest quality loss), stream fps
 * second, and only at emergency finalize recordings and stop analysis —
 * the OS is about to kill the camera at that point anyway.
 *
 * The values are PowerManager.THERMAL_STATUS_* (compile-time int
 * constants, so referencing the ladder is safe below API 29 — only the
 * listener registration in [CameraSessionManager] is version-gated).
 */
object ThermalLadder {
    const val STATUS_MODERATE = 2
    const val STATUS_SEVERE = 3
    const val STATUS_CRITICAL = 4
    const val STATUS_EMERGENCY = 5

    /**
     * Analysis-skip multiplier for [status] (1 = full cadence).
     *
     * [ecoBias] (the `eco` power profile, roadmap P5.2) shifts the
     * ladder one rung earlier, so cadence is shed while the device is
     * merely warm instead of waiting for it to be hot. Reacting at
     * MODERATE means the heat has already been produced; eco trades a
     * little responsiveness to avoid producing it.
     */
    fun analysisSkipMultiplier(status: Int, ecoBias: Boolean = false): Int =
        when (val s = if (ecoBias) status + 1 else status) {
            in STATUS_CRITICAL..Int.MAX_VALUE -> 8
            STATUS_SEVERE -> 4
            STATUS_MODERATE -> 2
            else -> 1
        }

    /**
     * Stream pacing-interval multiplier for [status] (1 = configured
     * fps); [ecoBias] shifts the ladder one rung earlier as above.
     */
    fun streamIntervalMultiplier(status: Int, ecoBias: Boolean = false): Long =
        when (val s = if (ecoBias) status + 1 else status) {
            in STATUS_CRITICAL..Int.MAX_VALUE -> 4L
            STATUS_SEVERE -> 2L
            else -> 1L
        }

    /** Whether [status] requires the emergency stop (finalize + halt). */
    fun isEmergency(status: Int): Boolean = status >= STATUS_EMERGENCY

    /**
     * Human-readable rung description for the Dart info event. Two
     * statuses on the same rung describe identically, so transitions
     * within a rung (e.g. none -> light) emit nothing.
     */
    fun describe(status: Int): String = when {
        status >= STATUS_EMERGENCY ->
            "emergency — recording finalized, analysis and streaming stopped"
        status >= STATUS_CRITICAL -> "critical — analysis skip x8, stream fps /4"
        status >= STATUS_SEVERE -> "severe — analysis skip x4, stream fps /2"
        status >= STATUS_MODERATE -> "moderate — analysis skip x2"
        else -> "nominal — full quality"
    }
}

/**
 * Contract for a camera session — either single-camera or dual-camera.
 *
 * Completion callbacks ([onResult]/[onReady]) may be invoked from the
 * session's camera handler thread (or inline on the caller's thread for
 * early failures); callers — the plugin — are responsible for hopping back
 * to the main thread before touching Pigeon.
 */
sealed interface CameraSession {
    fun startPreview()
    /**
     * Starts video recording. [videoBitrate] is the video encoding bitrate in
     * bits/second (null = platform default; values are coerced to a sane
     * minimum). A non-null [maxDurationMs] auto-stops the recording through
     * the same [stopRecording] path used by detection auto-stop, so the usual
     * VideoFileReady event fires; a manual [stopRecording] cancels the timer.
     * [audioEnabled] false records video-only — no audio source or encoder is
     * attached to the MediaRecorder(s) (null = true). Detection-triggered
     * recordings pass a null [maxDurationMs] and arm the shared auto-stop
     * slot themselves — only one recording (manual OR detection) exists at a
     * time, so the slot is never contended.
     */
    /**
     * [engine] selects the recording backend (P3.4 spike): null /
     * "mediaRecorder" is the production default; "mediaCodec" opts into
     * the experimental MediaCodec+MediaMuxer engine, sound included
     * (single-camera sessions only — dual falls back with a notice).
     */
    fun startRecording(
        outputDirectory: String?,
        videoBitrate: Long?,
        maxDurationMs: Long?,
        audioEnabled: Boolean?,
        videoCodec: String? = null,
        engine: String? = null,
        timelapseSpeed: Double? = null,
        composite: ApiCompositeConfig? = null,
    )
    fun pauseRecording()
    fun resumeRecording()
    fun stopRecording()
    fun stopPreview()
    /**
     * Captures a still photo asynchronously. The capture is issued into a
     * persistent JPEG target on the *live* session (no teardown, no preview
     * interruption); [onResult] is invoked from the camera callback thread
     * with the file path on success or the failure. [jpegQuality] (1–100)
     * overrides the platform default JPEG compression (null = default).
     */
    fun takePicture(
        cameraId: String?,
        jpegQuality: Long?,
        flashMode: String?,
        onResult: (Result<String>) -> Unit,
    )
    fun startAutoCapture(config: ApiAutoCaptureConfig)
    fun stopAutoCapture()
    /**
     * Starts native-side frame analysis. [onReady] resolves once the
     * configuration — including the synchronous TFLite model load when
     * [ApiFrameAnalysisConfig.modelPath] is set — has completed on the
     * camera thread: success when analysis is armed (or is a documented
     * no-op, e.g. a lens mismatch in single mode), failure when a configured
     * model failed to load (the `model_load_failed` error event still fires
     * for event-channel listeners; motion-only analysis keeps running).
     */
    fun startFrameAnalysis(
        config: ApiFrameAnalysisConfig,
        flutterApi: DuetMediaFlutterApi,
        onReady: (Result<Unit>) -> Unit,
    )
    fun stopFrameAnalysis()

    /** Suspends/resumes analysis without unloading the model (P5.5). */
    fun setAnalysisSuspended(suspended: Boolean)
    /**
     * Hot-swaps the detection model on every analyzer this session runs
     * (F2.5) without restarting analysis. [onDone] resolves once the load
     * has completed on the worker(s): failure when no analyzer is active
     * (`no_analysis`) or when the load failed on any analyzer
     * (`model_load_failed` — the previous model keeps running there).
     */
    fun setDetectionModel(modelPath: String, onDone: (Result<Unit>) -> Unit)
    /**
     * Starts (or reconfigures) JPEG frame streaming independent of detection.
     * Works without frame analysis active: the YUV pipeline runs in
     * pass-through mode (frames flow, detection skipped). A null duration
     * streams until [stopStreaming].
     *
     * [ApiStreamConfig.camera] selects which camera(s) to stream (null =
     * back). Single sessions stream their one camera when its lens matches
     * (BOTH always matches) and report a `stream_camera_unavailable` error
     * otherwise; dual sessions stream the primary (back), the secondary
     * (front), or both concurrently.
     */
    fun startStreaming(config: ApiStreamConfig)
    /** Stops frame streaming, whether manual or detection-triggered. */
    fun stopStreaming()

    /**
     * Rolling analysis-path measurements keyed by camera id (empty while no
     * analyzer runs). Counter reads are lock-free snapshots — callable from
     * any thread, cheap enough to poll every second.
     */
    fun perfStats(): Map<String, AnalyzerPerfStats>

    /**
     * Switches a single session to [cameraId] in place: the device is
     * reopened but the SurfaceProducer/texture survive, so the Flutter side
     * never re-initializes. Frame analysis and streaming are stopped (their
     * configuration is lens-specific). Fails with `unsupported` while a
     * recording is live/starting and in dual mode, and with `no_camera` for
     * an unknown id. [onResult] is invoked from the camera thread.
     */
    fun switchCamera(cameraId: String, onResult: (Result<Unit>) -> Unit)

    /**
     * The Flutter SurfaceProducer for the primary ([isPrimary]) or
     * secondary camera produced a fresh Surface (typically on app resume
     * with Impeller). Rebuild the capture session so frames flow again —
     * the previous session targets an abandoned Surface.
     */
    fun onPreviewSurfaceAvailable(isPrimary: Boolean)

    /**
     * The producer's Surface is about to be destroyed (typically on app
     * background with Impeller). The session must stop targeting it now: a
     * live recording is rebuilt without the preview target (encoding
     * continues); otherwise the capture session is torn down until
     * [onPreviewSurfaceAvailable].
     */
    fun onPreviewSurfaceCleanup(isPrimary: Boolean)

    // ---------------------------------------------------------------------
    // Capture controls. All dispatched through the camera-handler
    // confinement like every other mutator; the stored control state
    // (torch/zoom/regions) is composed into EVERY repeating-request rebuild
    // via CameraControlState.applyTo, so it survives preview/recording/
    // analysis-surface rebuilds. [cameraId] selects the target camera in
    // dual mode (null = primary); single sessions require null or their own
    // id and fail the callback otherwise.
    // ---------------------------------------------------------------------

    /**
     * Turns the torch on/off on the target camera's live repeating request.
     * Fails with `torch_unavailable` when the camera has no flash unit.
     */
    fun setTorch(enabled: Boolean, cameraId: String?, onResult: (Result<Unit>) -> Unit)
    /**
     * Sets the zoom (1.0 = none), clamped to the camera's supported range
     * (CONTROL_ZOOM_RATIO on API 30+, SCALER_CROP_REGION math below).
     */
    /**
     * Sets zoom, clamped to the camera's range. A positive
     * [rampDurationMs] animates to the target (stepped repeating-request
     * updates); the result resolves when the ramp has started.
     */
    fun setZoom(
        zoom: Double,
        cameraId: String?,
        rampDurationMs: Long?,
        onResult: (Result<Unit>) -> Unit,
    )
    /**
     * Sets the exposure-compensation offset in EV stops (clamped and
     * quantized to the camera's compensation step); 0.0 resets.
     */
    fun setExposureOffset(offset: Double, cameraId: String?, onResult: (Result<Unit>) -> Unit)
    /** Locks ("locked") or releases ("auto") focus at the current lens position. */
    fun setFocusMode(mode: String, cameraId: String?, onResult: (Result<Unit>) -> Unit)
    /** Locks ("locked") or releases ("auto") auto-exposure at its current values. */
    fun setExposureMode(mode: String, cameraId: String?, onResult: (Result<Unit>) -> Unit)
    /**
     * Sets the tap-to-focus point in normalized upright-preview coordinates
     * (0.0–1.0, x right, y down): AF regions + AF_MODE_AUTO + a one-shot
     * AF trigger. Null coordinates reset to continuous auto-focus and clear
     * the regions.
     */
    fun setFocusPoint(x: Double?, y: Double?, cameraId: String?, onResult: (Result<Unit>) -> Unit)
    /**
     * Sets the auto-exposure metering point (same coordinate contract as
     * [setFocusPoint]); null coordinates reset to default metering.
     */
    fun setExposurePoint(x: Double?, y: Double?, cameraId: String?, onResult: (Result<Unit>) -> Unit)

    /**
     * Applies the thermal degradation ladder for the given PowerManager
     * thermal status (P3.2). Levels below MODERATE run at full quality;
     * MODERATE/SEVERE/CRITICAL progressively shave analysis cadence and
     * stream fps; EMERGENCY and above finalize an in-flight recording
     * (videoFileReady still fires) and stop analysis/streaming before the
     * OS kills the camera. Safe from any thread; hops internally.
     */
    fun onThermalStatusChanged(status: Int)

    /**
     * Tears the session down asynchronously (P3.1): the work is posted to
     * the session's camera thread and [onReleased] fires there once the
     * camera is closed and every resource is released (the worker threads
     * then quit on their own shortly after). Idempotent; never blocks the
     * calling thread — re-init used to join the old session's thread for
     * up to ~2.3 s on the main thread.
     */
    fun release(onReleased: () -> Unit = {})
}
