package ni.devotion.duet_media

/**
 * Does what the app configured for a detection: take a photo, record, stream.
 *
 * Confined to the thread that owns the session.
 *
 * @param now a monotonic clock in milliseconds
 * @param canRecord false while a recording runs or starts. One that the user
 *   started is left alone.
 * @param record starts a recording for a detection
 */
internal class DetectionResponder(
    private val autoStop: RecordingAutoStop,
    private val now: () -> Long,
    private val canRecord: () -> Boolean,
    private val record: (ApiDetectionActionConfig) -> Unit,
) {
    private var defaults: ApiDetectionActionConfig? = null
    private var perClass: Map<Long, ApiDetectionActionConfig> = emptyMap()
    private var stream: ApiStreamConfig? = null
    private var photoIntervalMs = 0L
    private var lastPhotoMs: Long? = null

    /**
     * Takes the actions of [config]. Actions without a photo interval of their
     * own use [photoIntervalMs], the least time between two photos.
     */
    fun configure(config: ApiFrameAnalysisConfig, photoIntervalMs: Long) {
        defaults = config.actions
        perClass = config.classActions?.associate { it.classId to it.actions }.orEmpty()
        stream = config.stream
        this.photoIntervalMs = photoIntervalMs
        lastPhotoMs = null
    }

    fun clear() {
        defaults = null
        perClass = emptyMap()
        stream = null
    }

    /**
     * Whether the recording that runs depends on further detections. Once the
     * analysis stops nothing extends it any more, so it has to stop too. One
     * without a duration runs until the app stops it.
     */
    val ownsRecording: Boolean
        get() = autoStop.isDetectionRecording && defaults?.recordingDurationMs != null

    /**
     * A camera saw [classId].
     *
     * @param feed the frames of that camera
     * @param takePhoto takes a photo with that camera
     */
    fun onDetection(classId: Long, feed: FrameFeed, takePhoto: (StillCapture.Options) -> Unit) {
        val actions = perClass[classId] ?: defaults ?: return
        if (actions.takePhoto == true && photoIsDue(actions)) {
            takePhoto(StillCapture.Options(actions.photoOutputDirectory, actions.photoJpegQuality))
        }
        if (actions.startRecording == true) recordOrExtend(actions)
        if (actions.startStreaming == true) feed.streamForDetection(stream)
    }

    private fun photoIsDue(actions: ApiDetectionActionConfig): Boolean {
        val at = now()
        val last = lastPhotoMs
        if (last != null && at - last < (actions.photoIntervalMs ?: photoIntervalMs)) return false
        lastPhotoMs = at
        return true
    }

    private fun recordOrExtend(actions: ApiDetectionActionConfig) {
        if (!autoStop.isDetectionRecording) {
            if (!canRecord()) return
            autoStop.beginDetectionRecording()
            record(actions)
            if (!autoStop.isDetectionRecording) return
        }
        autoStop.extendDetectionRecording(
            windowMs = actions.recordingDurationMs,
            capMs = actions.maxRecordingDurationMs,
        )
    }
}
