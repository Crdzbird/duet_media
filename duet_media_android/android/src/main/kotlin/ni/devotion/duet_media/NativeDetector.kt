package ni.devotion.duet_media

/**
 * Kotlin bridge to the duet_media_native C++ detection algorithms.
 *
 * Each instance owns one native detector context (an opaque `jlong` handle).
 * Motion/human detection is stateful - it diffs the current frame against the
 * previous one stored in the context - so create a **separate** instance per
 * concurrent camera stream. Sharing one across the front and back cameras of
 * a dual session would diff frames from different cameras against each other.
 *
 * Call [close] (or use `use { }`) when finished to free the native context.
 * Native methods are registered in `JNI_OnLoad` (see `jni_bridge.cpp`).
 *
 * Results are returned as [FloatArray] to keep the JNI bridge minimal:
 * - [detectMotion] -> `[changePercentage, motionDetected (0/1)]`
 * - [detectHuman]  -> `[humanDetected (0/1), detectionCount, confidence]`
 */
class NativeDetector : AutoCloseable {

    private var handle: Long = nCreate()

    /**
     * Detects motion by frame-differencing a Y-plane against the previous.
     *
     * @param yPlane    luminance bytes (Y-plane from YUV_420_888)
     * @param width     frame width
     * @param height    frame height
     * @param rowStride bytes per row of [yPlane] (Image.Plane.rowStride);
     *                  pass [width] only if the plane is tightly packed
     * @param threshold change percentage to trigger (default 0.05)
     * @param deadZone  per-pixel diff to ignore (default 15)
     * @return `[changePercentage, motionDetected (0 or 1)]`
     */
    fun detectMotion(
        yPlane: ByteArray,
        width: Int,
        height: Int,
        rowStride: Int,
        threshold: Float,
        deadZone: Int,
    ): FloatArray = nDetectMotion(handle, yPlane, width, height, rowStride, threshold, deadZone)

    /**
     * Detects human-shaped regions via a grid-based heuristic.
     *
     * **Must** be called after [detectMotion] on the same frame, since the
     * human detector reuses this context's motion diff buffer.
     *
     * @param grayscale luminance bytes
     * @param width     frame width
     * @param height    frame height
     * @param rowStride bytes per row of [grayscale]
     * @return `[humanDetected (0/1), detectionCount, confidence]`
     */
    fun detectHuman(
        grayscale: ByteArray,
        width: Int,
        height: Int,
        rowStride: Int,
    ): FloatArray = nDetectHuman(handle, grayscale, width, height, rowStride)

    /** Resets this context's motion state (previous frame / diff buffer). */
    fun reset() {
        nResetMotion(handle)
    }

    /**
     * Loads a TFLite object-detection model from [modelPath] into this
     * context. Returns true on success; on failure [lastError] describes
     * what went wrong.
     */
    fun loadModel(
        modelPath: String,
        delegatePreference: Int = 0,
        numThreads: Int = 0,
    ): Boolean =
        nLoadModel(handle, modelPath.toByteArray(), delegatePreference, numThreads)

    /**
     * Returns the message for the most recent native failure on this context
     * (empty when the last operation succeeded). Set by [loadModel] and the
     * object-detection calls. The native buffer is per-context and not
     * synchronized - call from the same thread that made the failing call,
     * before issuing the next call on this instance.
     */
    fun lastError(): String = String(nLastError(handle))

    /**
     * Sets the clockwise turn in degrees that makes the next frames upright, so
     * the model sees them upright. Boxes keep referring to the frame itself.
     */
    fun setRotation(degrees: Int) = nSetRotation(handle, degrees)

    /** Delegate the loaded model runs on: xnnpack / cpu / none. */
    fun delegateName(): String = String(nDelegateName(handle))

    /**
     * Runs object detection on [yPlane]. Returns a flat [FloatArray] of
     * `n * 6`: `[classId, score, ymin, xmin, ymax, xmax]` per detection
     * (empty if none / no model loaded). Boxes are normalized [0,1].
     */
    fun detectObjects(
        yPlane: ByteArray,
        width: Int,
        height: Int,
        rowStride: Int,
        threshold: Float,
        maxDetections: Int = 16,
    ): FloatArray = nDetectObjects(
        handle, yPlane, width, height, rowStride, threshold, maxDetections,
    )

    /**
     * Full-color variant of [detectObjects]: runs detection on a complete
     * YUV_420_888 frame (Y + U + V planes). The native side converts to RGB
     * while resizing to the model input, which scores significantly better
     * than the grayscale path. U and V must share [uvRowStride] and
     * [uvPixelStride] (guaranteed by YUV_420_888).
     */
    fun detectObjectsYuv(
        yPlane: ByteArray,
        uPlane: ByteArray,
        vPlane: ByteArray,
        width: Int,
        height: Int,
        yRowStride: Int,
        uvRowStride: Int,
        uvPixelStride: Int,
        threshold: Float,
        maxDetections: Int = 16,
    ): FloatArray = nDetectObjectsYuv(
        handle, yPlane, uPlane, vPlane,
        width, height, yRowStride, uvRowStride, uvPixelStride, threshold,
        maxDetections,
    )

    /** Frees the native context. Idempotent. */
    override fun close() {
        if (handle != 0L) {
            nDestroy(handle)
            handle = 0L
        }
    }

    companion object {
        init {
            System.loadLibrary("duet_media_native")
        }

        @JvmStatic
        external fun nCreate(): Long

        @JvmStatic
        external fun nDestroy(handle: Long)

        @JvmStatic
        external fun nResetMotion(handle: Long)

        @JvmStatic
        external fun nDetectMotion(
            handle: Long,
            yPlane: ByteArray,
            width: Int,
            height: Int,
            rowStride: Int,
            threshold: Float,
            deadZone: Int,
        ): FloatArray

        @JvmStatic
        external fun nDetectHuman(
            handle: Long,
            grayscale: ByteArray,
            width: Int,
            height: Int,
            rowStride: Int,
        ): FloatArray

        @JvmStatic
        external fun nLastError(handle: Long): ByteArray

        @JvmStatic
        external fun nSetRotation(handle: Long, degrees: Int)

        @JvmStatic
        external fun nDelegateName(handle: Long): ByteArray

        /**
         * Whether model-backed object detection can run in this build.
         *
         * False when the app does not depend on `duet_media_detection`:
         * the TFLite symbols are bound with `dlopen` at first use, so the
         * runtime's absence is a packaging fact this call discovers rather
         * than a device limitation. Motion, human and low-light analysis
         * work either way.
         *
         * Takes no handle: the runtime's presence is a property of the
         * process, so a capability query need not create a context first.
         * Touching this triggers the companion's `System.loadLibrary`, so
         * callers that must not throw should guard the call - see
         * [DeviceCapabilityChecker].
         */
        @JvmStatic
        external fun nObjectDetectionAvailable(): Boolean

        @JvmStatic
        external fun nLoadModel(
            handle: Long,
            modelPathUtf8: ByteArray,
            delegatePreference: Int,
            numThreads: Int,
        ): Boolean

        @JvmStatic
        external fun nDetectObjects(
            handle: Long,
            yPlane: ByteArray,
            width: Int,
            height: Int,
            rowStride: Int,
            threshold: Float,
            maxDetections: Int,
        ): FloatArray

        @JvmStatic
        external fun nDetectObjectsYuv(
            handle: Long,
            yPlane: ByteArray,
            uPlane: ByteArray,
            vPlane: ByteArray,
            width: Int,
            height: Int,
            yRowStride: Int,
            uvRowStride: Int,
            uvPixelStride: Int,
            threshold: Float,
            maxDetections: Int,
        ): FloatArray
    }
}
