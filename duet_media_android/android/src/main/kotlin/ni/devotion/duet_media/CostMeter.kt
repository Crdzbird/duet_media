package ni.devotion.duet_media

/**
 * Mean and maximum of a duration over a reporting window, for the
 * live frame cost logs. Single-thread confined; [report] resets it.
 */
class CostMeter {
    private var count = 0
    private var totalNs = 0L
    private var maxNs = 0L

    /** Adds one measured duration in nanoseconds. */
    fun add(ns: Long) {
        count++
        totalNs += ns
        if (ns > maxNs) maxNs = ns
    }

    /** "mean/max us x count" for the window, then starts a new window. */
    fun report(): String {
        val text = if (count == 0) {
            "none"
        } else {
            "${totalNs / count / 1_000}/${maxNs / 1_000} us x$count"
        }
        count = 0
        totalNs = 0L
        maxNs = 0L
        return text
    }
}
