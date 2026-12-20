package ni.devotion.duet_media

/**
 * This result with an error that has a code an app can compare. An exception
 * without one gets [code] instead of the name of its class.
 */
internal fun <T> Result<T>.coded(code: String): Result<T> {
    val error = exceptionOrNull() ?: return this
    if (error is FlutterError) return this
    return Result.failure(FlutterError(code, error.message ?: "Unknown error"))
}
