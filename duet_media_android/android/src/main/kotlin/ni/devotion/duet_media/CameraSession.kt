package ni.devotion.duet_media

/**
 * A running camera setup, with one camera or with two.
 *
 * Every method can be called from any thread and returns at once; the work runs
 * on the thread of the session. A result callback is called exactly once, on
 * that thread or, when the session is already released, on the caller's. The
 * plugin hops to the main thread before it answers Dart.
 *
 * A session reports everything else as an event through
 * [CameraSessionManager].
 */
internal sealed interface CameraSession {
    /** Opens the cameras, or shows the preview again after [stopPreview]. */
    fun startPreview()

    /** Closes the preview and keeps the cameras open. */
    fun stopPreview()

    /**
     * Records until [stopRecording], or until a limit in [request]. Each end
     * sends the same events.
     */
    fun startRecording(request: RecordingRequest)

    fun pauseRecording()

    fun resumeRecording()

    /** Ends the recording; one that is still starting is cancelled. */
    fun stopRecording()

    /**
     * Takes a photo without touching the preview or a recording and answers
     * with its path.
     *
     * @param cameraId null for the main camera
     */
    fun takePicture(
        cameraId: String?,
        options: StillCapture.Options,
        onResult: (Result<String>) -> Unit,
    )

    fun startAutoCapture(config: ApiAutoCaptureConfig)

    fun stopAutoCapture()

    /**
     * Analyzes frames. [onReady] answers once frames are analyzed; a model is
     * loaded later, and one that fails sends `model_load_failed`.
     */
    fun startFrameAnalysis(
        config: ApiFrameAnalysisConfig,
        flutterApi: DuetMediaFlutterApi,
        onReady: (Result<Unit>) -> Unit,
    )

    fun stopFrameAnalysis()

    /** Pauses the analysis and keeps its model loaded, and back. */
    fun setAnalysisSuspended(suspended: Boolean)

    /**
     * Loads another model while the analysis runs. Fails with `no_analysis`, or
     * with `model_load_failed` and the old model still in place.
     */
    fun setDetectionModel(modelPath: String, onDone: (Result<Unit>) -> Unit)

    /**
     * Streams frames as JPEG, with or without analysis, or changes the stream
     * that runs. Without a duration it runs until [stopStreaming].
     */
    fun startStreaming(config: ApiStreamConfig)

    /** Stops the stream, also one that a detection started. */
    fun stopStreaming()

    /** Measurements of each analyzer, by camera id. Cheap and never waits. */
    fun perfStats(): Map<String, AnalyzerPerfStats>

    /**
     * Shows [cameraId] on the same texture. Stops analysis and streaming, which
     * belong to a camera. Fails with `unsupported` during a recording and in
     * dual mode, and with `no_camera` for an unknown id.
     */
    fun switchCamera(cameraId: String, onResult: (Result<Unit>) -> Unit)

    /**
     * Changes torch, zoom, focus or exposure of a camera. The setting stays
     * until it is changed again, also when the capture session is replaced.
     *
     * @param cameraId null for the main camera. Any id that is not part of the
     *   session fails with `invalid_camera_id`.
     */
    fun control(
        cameraId: String?,
        onResult: (Result<Unit>) -> Unit,
        change: (CameraControls) -> Result<Unit>,
    )

    /**
     * Flutter made a new surface for a texture, usually when the app comes back
     * from the background. The old one is gone, so the preview moves to it.
     */
    fun onPreviewSurfaceAvailable(isPrimary: Boolean)

    /**
     * Flutter is about to take a surface away. A camera that keeps drawing on
     * it loses its whole session, so a recording goes on without a preview and
     * anything else stops until [onPreviewSurfaceAvailable].
     */
    fun onPreviewSurfaceCleanup(isPrimary: Boolean)

    /** Applies the [ThermalLadder] to a status of the power manager. */
    fun onThermalStatusChanged(status: Int)

    /** Closes everything. [onReleased] is called when the cameras are free. */
    fun release(onReleased: () -> Unit = {})
}

/** The encoder for the codec name that Dart sends; H.264 by default. */
internal fun videoEncoderFor(videoCodec: String?): Int = when (videoCodec) {
    "hevc" -> android.media.MediaRecorder.VideoEncoder.HEVC
    else -> android.media.MediaRecorder.VideoEncoder.H264
}
