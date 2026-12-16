package ni.devotion.duet_media

/**
 * Loads the model at [path] in every analyzer and reports once, when the last
 * one is done. The first error wins; an analyzer that failed keeps its model.
 * The loads finish on other threads.
 */
internal fun swapModel(
    analyzers: List<FrameAnalyzer>,
    path: String,
    onDone: (Result<Unit>) -> Unit,
) {
    if (analyzers.isEmpty()) {
        val message = "setDetectionModel requires active frame analysis"
        onDone(Result.failure(FlutterError("no_analysis", message, null)))
        return
    }
    val lock = Any()
    var pending = analyzers.size
    var failure: FlutterError? = null
    for (analyzer in analyzers) {
        analyzer.setModel(path) { loaded, error ->
            val finished = synchronized(lock) {
                if (!loaded && failure == null) {
                    failure = FlutterError("model_load_failed", error, null)
                }
                --pending == 0
            }
            if (finished) onDone(failure?.let { Result.failure(it) } ?: Result.success(Unit))
        }
    }
}
