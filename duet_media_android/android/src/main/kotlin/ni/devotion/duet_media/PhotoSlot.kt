package ni.devotion.duet_media

/**
 * The one photo a session may have in flight, and the rule that decides which
 * image belongs to it.
 *
 * A request and its image come from different threads of the camera service, so
 * either can be first. The sensor timestamp is the only thing that ties them
 * together: an image without the timestamp of the request is a late one from a
 * photo that already timed out, and must not answer this request. An image that
 * comes first waits here until the request learns its timestamp.
 *
 * Generic in the image type [I] so the rule can be tested without a camera.
 * Not thread safe.
 */
internal class PhotoSlot<I : Any>(
    private val timestampOf: (I) -> Long,
    private val close: (I) -> Unit,
) {
    /** A photo that was asked for and has no result yet. */
    class Request(
        val cameraId: String,
        val path: String,
        val onResult: (Result<String>) -> Unit,
    ) {
        internal var timestamp: Long? = null
    }

    private var current: Request? = null
    private var early: I? = null

    val isBusy: Boolean get() = current != null

    /** Takes the slot. False when another photo is in flight. */
    fun begin(request: Request): Boolean {
        if (current != null) return false
        current = request
        return true
    }

    /** The exposure of [request] started. Returns its image if it waits here. */
    fun started(request: Request, timestamp: Long): I? {
        if (current !== request) return null
        request.timestamp = timestamp
        val image = early ?: return null
        early = null
        return image.takeIfTakenAt(timestamp)
    }

    /**
     * An image of [cameraId] arrived. Returns it when it is the photo in
     * flight; keeps it when that is not known yet, and closes it otherwise.
     */
    fun arrived(cameraId: String, image: I): I? {
        val request = current
        if (request == null || request.cameraId != cameraId) {
            close(image)
            return null
        }
        val expected = request.timestamp
        if (expected != null) return image.takeIfTakenAt(expected)
        dropEarly()
        early = image
        return null
    }

    /** Frees the slot of [request]. False when it is not in flight any more. */
    fun end(request: Request): Boolean {
        if (current !== request) return false
        take()
        return true
    }

    /** Frees the slot and returns the request that was in it. */
    fun take(): Request? {
        val request = current
        current = null
        dropEarly()
        return request
    }

    private fun I.takeIfTakenAt(timestamp: Long): I? {
        if (timestampOf(this) == timestamp) return this
        close(this)
        return null
    }

    private fun dropEarly() {
        early?.let(close)
        early = null
    }
}
