package ni.devotion.duet_media

/** How warm the device is, and how much work that leaves for each camera. */
internal class ThermalState {
    /** The last status of the power manager, 0 when the device is cool. */
    var status = 0

    /** Whether work is already shed while the device is only warming up. */
    @Volatile
    var eco = false

    /** Analysis looks at one frame in this many. */
    val analysisSkip: Int get() = ThermalLadder.analysisSkipMultiplier(status, eco)

    /** The time between two live frames grows by this factor. */
    val streamInterval: Long get() = ThermalLadder.streamIntervalMultiplier(status, eco)
}
