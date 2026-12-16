package ni.devotion.duet_media

/**
 * Thermal degradation ladder (roadmap P3.2), shared by both sessions.
 * Policy: shave analysis cadence first (cheapest quality loss), stream fps
 * second, and only at emergency finalize recordings and stop analysis -
 * the OS is about to kill the camera at that point anyway.
 *
 * The values are PowerManager.THERMAL_STATUS_* (compile-time int
 * constants, so referencing the ladder is safe below API 29 - only the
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
            "emergency - recording finalized, analysis and streaming stopped"
        status >= STATUS_CRITICAL -> "critical - analysis skip x8, stream fps /4"
        status >= STATUS_SEVERE -> "severe - analysis skip x4, stream fps /2"
        status >= STATUS_MODERATE -> "moderate - analysis skip x2"
        else -> "nominal - full quality"
    }
}

