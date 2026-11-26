package ni.devotion.duet_media

/**
 * Cameras lost to another client, waiting to be reported free, plus the
 * cameras the camera service currently reports unavailable.
 *
 * A lost camera is ready once no camera is unavailable at all. Checking
 * only the lost id is not enough: face unlock opening the front camera
 * can evict the back camera through a concurrency conflict, and the back
 * camera then looks available while reopening it would fail again for as
 * long as face unlock holds the front one. After a loss this plugin holds
 * no camera itself, so "nothing unavailable" means nobody is in the way.
 * Main-thread confined.
 */
internal class CameraWatchList {
    private val watched = mutableSetOf<String>()
    private val unavailable = mutableSetOf<String>()

    /** True when no camera is being watched. */
    val isEmpty: Boolean get() = watched.isEmpty()

    /** Starts watching [cameraId]; true when it was not watched yet. */
    fun arm(cameraId: String): Boolean = watched.add(cameraId)

    /** The camera service reported [cameraId] available. */
    fun markAvailable(cameraId: String) {
        unavailable.remove(cameraId)
    }

    /** The camera service reported [cameraId] unavailable (open or gone). */
    fun markUnavailable(cameraId: String) {
        unavailable.add(cameraId)
    }

    /**
     * The watched cameras that can be reopened now, each returned once;
     * empty while any camera is unavailable.
     */
    fun takeReady(): List<String> {
        if (unavailable.isNotEmpty()) return emptyList()
        val ready = watched.toList()
        watched.clear()
        return ready
    }

    /** Forgets the availability state, before a registration replays it. */
    fun resetAvailability() {
        unavailable.clear()
    }

    /** Stops watching every camera and forgets the availability state. */
    fun clear() {
        watched.clear()
        unavailable.clear()
    }
}
